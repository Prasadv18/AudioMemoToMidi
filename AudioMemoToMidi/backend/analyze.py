
#!/usr/bin/env python3
"""
AudioMemoToMIDI - Backend Analysis Script
Usage: python analyze.py <input> <output.mid> [--bpm 120] [--quantize 4]

--bpm       override auto-detected BPM with a fixed value
--quantize  grid divisor: 1=quarter, 2=eighth, 4=sixteenth, 8=thirtysecond
"""

import sys, json, os, tempfile, argparse, warnings
warnings.filterwarnings("ignore")  # suppress all Python warnings (TF version etc)

# Suppress TensorFlow logs before import
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "3"
os.environ["PYTHONWARNINGS"] = "ignore"

import logging
logging.getLogger("absl").setLevel(logging.ERROR)
logging.getLogger("tensorflow").setLevel(logging.ERROR)

import numpy as np

class NumpyEncoder(json.JSONEncoder):
    """Converts numpy int64/float64 to native Python types for JSON serialization."""
    def default(self, obj):
        if isinstance(obj, np.integer): return int(obj)
        if isinstance(obj, np.floating): return float(obj)
        if isinstance(obj, np.ndarray): return obj.tolist()
        return super().default(obj)

MINIMUM_NOTE_LENGTH_MS = 120
NOTE_MERGE_GAP_MS      = 80
ONSET_THRESHOLD        = 0.4
FRAME_THRESHOLD        = 0.25
TICKS_PER_BEAT         = 480

def merge_notes(notes, gap_ms=80):
    if not notes:
        return notes
    notes = sorted(notes, key=lambda n: n[0])
    gap_sec = gap_ms / 1000.0
    merged = [list(notes[0])]
    for start, end, pitch, velocity in notes[1:]:
        prev = merged[-1]
        if pitch == prev[2] and (start - prev[1]) <= gap_sec:
            prev[1] = max(prev[1], end)
            prev[3] = max(prev[3], velocity)
        else:
            merged.append([start, end, pitch, velocity])
    return [tuple(n) for n in merged]

def analyze_audio(input_path, output_midi_path, manual_bpm=None, quantize_divisor=2, onset_threshold=0.4, frame_threshold=0.25):
    results = {}

    # ── 1. PITCH DETECTION ─────────────────────────────────────────────────
    print("🎵 Running pitch detection (Basic Pitch)...", flush=True)
    try:
        from basic_pitch.inference import predict
        from basic_pitch import ICASSP_2022_MODEL_PATH

        _, midi_data, _ = predict(
            input_path,
            ICASSP_2022_MODEL_PATH,
            onset_threshold=onset_threshold,
            frame_threshold=frame_threshold,
            minimum_note_length=MINIMUM_NOTE_LENGTH_MS,
            minimum_frequency=32.7,
            maximum_frequency=2093.0,
            multiple_pitch_bends=False,
            melodia_trick=True,
        )
        raw_notes = [(n.start, n.end, n.pitch, n.velocity)
                     for inst in midi_data.instruments for n in inst.notes]
        notes_detected = merge_notes(raw_notes, gap_ms=NOTE_MERGE_GAP_MS)
        print(f"  Raw notes: {len(raw_notes)} → After merge: {len(notes_detected)}", flush=True)
        results["pitch_method"] = "basic_pitch"
    except Exception as e:
        print(f"  ⚠️  Basic Pitch failed ({e}), falling back to librosa...", flush=True)
        midi_data = None
        notes_detected = None
        results["pitch_method"] = "librosa_fallback"

    # ── 2. BPM ─────────────────────────────────────────────────────────────
    print("🥁 Detecting BPM...", flush=True)
    import librosa
    y, sr = librosa.load(input_path, sr=None, mono=True)

    if manual_bpm:
        bpm = float(round(manual_bpm))
        print(f"  ✅ BPM (manual): {bpm}", flush=True)
    else:
        tempo, _ = librosa.beat.beat_track(y=y, sr=sr, units='frames')
        bpm = float(round(float(tempo)))
        print(f"  ✅ BPM (auto): {bpm}", flush=True)

    results["bpm"] = bpm

    beat_frames = librosa.beat.beat_track(y=y, sr=sr, units='frames')[1]
    beat_times  = librosa.frames_to_time(beat_frames, sr=sr)
    onset_frames = librosa.onset.onset_detect(y=y, sr=sr, units='frames')
    onset_times  = librosa.frames_to_time(onset_frames, sr=sr)

    # ── 3. TIME SIGNATURE ──────────────────────────────────────────────────
    print("📐 Inferring time signature...", flush=True)
    time_sig = infer_time_signature(beat_times, onset_times)
    results["time_signature"] = time_sig
    print(f"  ✅ {time_sig['numerator']}/{time_sig['denominator']}", flush=True)

    # ── 4. KEY SIGNATURE ───────────────────────────────────────────────────
    print("🎼 Detecting key signature...", flush=True)
    try:
        from music21 import converter
        if midi_data is not None:
            with tempfile.NamedTemporaryFile(suffix='.mid', delete=False) as tmp:
                tmp_path = tmp.name
            midi_data.write(tmp_path)
            score = converter.parse(tmp_path)
            os.unlink(tmp_path)
            key = score.analyze('key')
            key_name, key_mode = str(key.tonic.name), key.mode
            key_name = key_name.replace('-', 'b')  # Fix flat key signature naming crash (e.g. B- -> Bb)
        else:
            key_name, key_mode = chromagram_key_detect(y, sr)
    except Exception as e:
        print(f"  ⚠️  music21 failed ({e})", flush=True)
        key_name, key_mode = chromagram_key_detect(y, sr)

    results["key"] = {"name": key_name, "mode": key_mode}
    print(f"  ✅ Key: {key_name} {key_mode}", flush=True)

    # ── 5. BUILD MIDI ──────────────────────────────────────────────────────
    print("💾 Writing MIDI file...", flush=True)
    import mido
    from mido import MidiFile, MidiTrack, Message, MetaMessage

    mid = MidiFile(type=1, ticks_per_beat=TICKS_PER_BEAT)
    grid = TICKS_PER_BEAT // quantize_divisor

    # Meta track
    meta_track = MidiTrack()
    mid.tracks.append(meta_track)
    us_per_beat = int(60_000_000 / bpm)
    meta_track.append(MetaMessage('set_tempo', tempo=us_per_beat, time=0))
    meta_track.append(MetaMessage('time_signature',
        numerator=time_sig['numerator'], denominator=time_sig['denominator'],
        clocks_per_click=24, notated_32nd_notes_per_beat=8, time=0))
    meta_track.append(MetaMessage('key_signature',
        key=f"{key_name}{'m' if key_mode == 'minor' else ''}", time=0))
    meta_track.append(MetaMessage('track_name', name='Metadata', time=0))
    meta_track.append(MetaMessage('end_of_track', time=0))

    # Note track
    note_track = MidiTrack()
    mid.tracks.append(note_track)
    note_track.append(MetaMessage('track_name', name='Melody', time=0))

    midi_notes_out = []   # for JSON output to Swift

    if notes_detected:
        events = []
        for (start, end, pitch, velocity) in notes_detected:
            start_tick = round(start * bpm / 60.0 * TICKS_PER_BEAT / grid) * grid
            end_tick   = round(end   * bpm / 60.0 * TICKS_PER_BEAT / grid) * grid
            if end_tick <= start_tick:
                end_tick = start_tick + grid
            vel = min(int(velocity), 100)
            events.append(('note_on',  start_tick, pitch, vel))
            events.append(('note_off', end_tick,   pitch, 0))
            midi_notes_out.append({
                "pitch": pitch,
                "start_tick": start_tick,
                "end_tick": end_tick,
                "velocity": vel,
                "start_sec": start,
                "end_sec": end
            })

        events.sort(key=lambda x: (x[1], 0 if x[0] == 'note_off' else 1))
        current_tick = 0
        for (etype, tick, pitch, vel) in events:
            note_track.append(Message(etype, note=pitch, velocity=vel,
                                      time=max(0, tick - current_tick)))
            current_tick = tick
    else:
        # librosa fallback
        pitches, magnitudes = librosa.piptrack(y=y, sr=sr)
        hop = 512
        prev_pitch, prev_tick = None, 0
        for frame_idx in range(pitches.shape[1]):
            freq_idx = magnitudes[:, frame_idx].argmax()
            freq = pitches[freq_idx, frame_idx]
            if freq > 0:
                mp = int(np.round(librosa.hz_to_midi(freq)))
                mp = max(0, min(127, mp))
                tick = round(frame_idx * hop / sr * bpm / 60.0 * TICKS_PER_BEAT / grid) * grid
                if mp != prev_pitch:
                    if prev_pitch is not None:
                        note_track.append(Message('note_off', note=prev_pitch, velocity=0,
                                                  time=max(0, tick - prev_tick)))
                        midi_notes_out.append({
                            "pitch": prev_pitch,
                            "start_tick": prev_tick,
                            "end_tick": tick,
                            "velocity": 80,
                            "start_sec": prev_tick / (bpm / 60.0 * TICKS_PER_BEAT) if bpm > 0 else 0,
                            "end_sec": tick / (bpm / 60.0 * TICKS_PER_BEAT) if bpm > 0 else 0
                        })
                    note_track.append(Message('note_on', note=mp, velocity=80, time=0))
                    prev_pitch, prev_tick = mp, tick
        if prev_pitch is not None:
            note_track.append(Message('note_off', note=prev_pitch, velocity=0, time=TICKS_PER_BEAT))

    note_track.append(MetaMessage('end_of_track', time=0))
    mid.save(output_midi_path)

    results["output"]       = output_midi_path
    results["notes"]        = midi_notes_out
    results["ticks_per_beat"] = TICKS_PER_BEAT
    print(f"  ✅ Saved: {output_midi_path} ({len(midi_notes_out)} notes)", flush=True)
    return results


def infer_time_signature(beat_times, onset_times):
    if len(beat_times) < 4:
        return {"numerator": 4, "denominator": 4}
    beats_3 = sum(1 for i in range(len(beat_times)-1)
                  if np.sum((onset_times >= beat_times[i]) & (onset_times < beat_times[i+1])) == 3)
    beats_4 = sum(1 for i in range(len(beat_times)-1)
                  if np.sum((onset_times >= beat_times[i]) & (onset_times < beat_times[i+1])) == 4)
    return {"numerator": 3 if beats_3 > beats_4 else 4, "denominator": 4}


def chromagram_key_detect(y, sr):
    import librosa
    chroma = librosa.feature.chroma_cqt(y=y, sr=sr).mean(axis=1)
    major = np.array([6.35,2.23,3.48,2.33,4.38,4.09,2.52,5.19,2.39,3.66,2.29,2.88])
    minor = np.array([6.33,2.68,3.52,5.38,2.60,3.53,2.54,4.75,3.98,2.69,3.34,3.17])
    names = ['C','C#','D','Eb','E','F','F#','G','Ab','A','Bb','B']
    best, key, mode = -np.inf, 'C', 'major'
    for i in range(12):
        r = np.roll(chroma, -i)
        if (s := np.corrcoef(r, major)[0,1]) > best: best, key, mode = s, names[i], 'major'
        if (s := np.corrcoef(r, minor)[0,1]) > best: best, key, mode = s, names[i], 'minor'
    return key, mode


def write_midi_from_json(json_path, output_midi_path):
    """Fast-path MIDI writer that skips heavy TensorFlow/Librosa imports."""
    import json
    with open(json_path, 'r') as f:
        data = json.load(f)
    
    bpm = float(data["bpm"])
    key_name = data["key_name"].replace('-', 'b')
    key_mode = data["key_mode"]
    time_sig = data.get("time_signature", "4/4")
    try:
        num, den = map(int, time_sig.split('/'))
    except Exception:
        num, den = 4, 4
    
    ticks_per_beat = data.get("ticks_per_beat", 480)
    notes = data.get("notes", [])
    
    import mido
    from mido import MidiFile, MidiTrack, Message, MetaMessage
    
    mid = MidiFile(type=1, ticks_per_beat=ticks_per_beat)
    
    # Meta track
    meta_track = MidiTrack()
    mid.tracks.append(meta_track)
    us_per_beat = int(60_000_000 / bpm)
    meta_track.append(MetaMessage('set_tempo', tempo=us_per_beat, time=0))
    meta_track.append(MetaMessage('time_signature',
        numerator=num, denominator=den,
        clocks_per_click=24, notated_32nd_notes_per_beat=8, time=0))
    meta_track.append(MetaMessage('key_signature',
        key=f"{key_name}{'m' if key_mode == 'minor' else ''}", time=0))
    meta_track.append(MetaMessage('track_name', name='Metadata', time=0))
    meta_track.append(MetaMessage('end_of_track', time=0))
    
    # Note track
    note_track = MidiTrack()
    mid.tracks.append(note_track)
    note_track.append(MetaMessage('track_name', name='Melody', time=0))
    
    events = []
    for n in notes:
        start_tick = int(n["start_tick"])
        end_tick = int(n["end_tick"])
        pitch = int(n["pitch"])
        velocity = int(n["velocity"])
        
        events.append(('note_on',  start_tick, pitch, velocity))
        events.append(('note_off', end_tick,   pitch, 0))
        
    events.sort(key=lambda x: (x[1], 0 if x[0] == 'note_off' else 1))
    current_tick = 0
    for (etype, tick, pitch, vel) in events:
        note_track.append(Message(etype, note=pitch, velocity=vel,
                                  time=max(0, tick - current_tick)))
        current_tick = tick
        
    note_track.append(MetaMessage('end_of_track', time=0))
    mid.save(output_midi_path)
    print(f"  ✅ Saved MIDI via fast-path: {output_midi_path} ({len(notes)} notes)", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("input", nargs="?", default=None)
    parser.add_argument("output")
    parser.add_argument("--bpm",      type=float, default=None)
    parser.add_argument("--quantize", type=int,   default=2)
    parser.add_argument("--onset-threshold", type=float, default=0.4)
    parser.add_argument("--frame-threshold", type=float, default=0.25)
    parser.add_argument("--write-midi-json", type=str, default=None)
    args = parser.parse_args()

    if args.write_midi_json:
        write_midi_from_json(args.write_midi_json, args.output)
    else:
        if not args.input:
            print("❌ Input file required when not using --write-midi-json")
            sys.exit(1)
        if not os.path.exists(args.input):
            print(f"❌ File not found: {args.input}")
            sys.exit(1)

        results = analyze_audio(args.input, args.output,
                                 manual_bpm=args.bpm,
                                 quantize_divisor=args.quantize,
                                 onset_threshold=args.onset_threshold,
                                 frame_threshold=args.frame_threshold)
        print("\n📊 RESULTS JSON:")
        print(json.dumps(results, indent=2, cls=NumpyEncoder))
