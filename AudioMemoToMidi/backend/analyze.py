#!/usr/bin/env python3
"""
AudioMemoToMIDI - Backend Analysis Script
Usage: python analyze.py <input_audio_file> <output_midi_file>

Dependencies (install once):
    pip install basic-pitch librosa music21 mido numpy
"""

import sys
import json
import os
import tempfile
import argparse
import numpy as np

# ── Tuning knobs ────────────────────────────────────────────────────────────
MINIMUM_NOTE_LENGTH_MS  = 120    # ignore notes shorter than this (ms)
NOTE_MERGE_GAP_MS       = 80     # merge same-pitch notes closer than this (ms)
ONSET_THRESHOLD         = 0.4    # lower = more notes detected (0.0–1.0)
FRAME_THRESHOLD         = 0.25   # lower = longer sustained notes (0.0–1.0)
QUANTIZE_GRID           = 8      # 4=16th notes, 8=8th notes, 16=quarter notes
# ────────────────────────────────────────────────────────────────────────────

def merge_notes(notes, gap_ms=80):
    """
    Merge consecutive notes of the same pitch that are closer than gap_ms apart.
    notes: list of (start_sec, end_sec, pitch, velocity)
    Returns merged list.
    """
    if not notes:
        return notes

    # Sort by start time
    notes = sorted(notes, key=lambda n: n[0])
    gap_sec = gap_ms / 1000.0
    merged = [list(notes[0])]

    for start, end, pitch, velocity in notes[1:]:
        prev = merged[-1]
        # Same pitch and gap is small enough → extend previous note
        if pitch == prev[2] and (start - prev[1]) <= gap_sec:
            prev[1] = max(prev[1], end)   # extend end time
            prev[3] = max(prev[3], velocity)  # keep loudest velocity
        else:
            merged.append([start, end, pitch, velocity])

    return [tuple(n) for n in merged]


def analyze_audio(input_path: str, output_midi_path: str):
    results = {}

    # ── 1. PITCH DETECTION via Basic Pitch ─────────────────────────────────
    print("🎵 Running pitch detection (Basic Pitch)...", flush=True)
    try:
        from basic_pitch.inference import predict
        from basic_pitch import ICASSP_2022_MODEL_PATH

        model_output, midi_data, note_events = predict(
            input_path,
            ICASSP_2022_MODEL_PATH,
            onset_threshold=ONSET_THRESHOLD,
            frame_threshold=FRAME_THRESHOLD,
            minimum_note_length=MINIMUM_NOTE_LENGTH_MS,
            minimum_frequency=32.7,       # C1
            maximum_frequency=2093.0,     # C7
            multiple_pitch_bends=False,
            melodia_trick=True,           # improves melody continuity for humming
        )

        raw_notes = [(n.start, n.end, n.pitch, n.velocity)
                     for inst in midi_data.instruments
                     for n in inst.notes]

        # Merge fragmented sustained notes
        notes_detected = merge_notes(raw_notes, gap_ms=NOTE_MERGE_GAP_MS)
        print(f"  Raw notes: {len(raw_notes)} → After merge: {len(notes_detected)}", flush=True)
        results["pitch_method"] = "basic_pitch"

    except Exception as e:
        print(f"  ⚠️  Basic Pitch failed ({e}), falling back to librosa...", flush=True)
        midi_data = None
        notes_detected = None
        results["pitch_method"] = "librosa_fallback"

    # ── 2. TEMPO / BPM DETECTION ───────────────────────────────────────────
    print("🥁 Detecting BPM and rhythm...", flush=True)
    import librosa

    y, sr = librosa.load(input_path, sr=None, mono=True)
    tempo, beat_frames = librosa.beat.beat_track(y=y, sr=sr, units='frames')
    bpm = float(np.round(tempo, 1))
    beat_times = librosa.frames_to_time(beat_frames, sr=sr)
    onset_frames = librosa.onset.onset_detect(y=y, sr=sr, units='frames')
    onset_times = librosa.frames_to_time(onset_frames, sr=sr)
    results["bpm"] = bpm
    print(f"  ✅ BPM: {bpm}", flush=True)

    # ── 3. TIME SIGNATURE ──────────────────────────────────────────────────
    print("📐 Inferring time signature...", flush=True)
    time_sig = infer_time_signature(beat_times, onset_times)
    results["time_signature"] = time_sig
    print(f"  ✅ Time Signature: {time_sig['numerator']}/{time_sig['denominator']}", flush=True)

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
            key_name = str(key.tonic.name)
            key_mode = key.mode
        else:
            key_name, key_mode = chromagram_key_detect(y, sr)
    except Exception as e:
        print(f"  ⚠️  music21 failed ({e}), using chromagram...", flush=True)
        key_name, key_mode = chromagram_key_detect(y, sr)

    results["key"] = {"name": key_name, "mode": key_mode}
    print(f"  ✅ Key: {key_name} {key_mode}", flush=True)

    # ── 5. BUILD FINAL MIDI ─────────────────────────────────────────────────
    print("💾 Writing MIDI file...", flush=True)
    import mido
    from mido import MidiFile, MidiTrack, Message, MetaMessage

    mid = MidiFile(type=1, ticks_per_beat=480)
    ticks_per_beat = 480

    # Meta track
    meta_track = MidiTrack()
    mid.tracks.append(meta_track)
    us_per_beat = int(60_000_000 / bpm)
    meta_track.append(MetaMessage('set_tempo', tempo=us_per_beat, time=0))
    meta_track.append(MetaMessage(
        'time_signature',
        numerator=time_sig['numerator'],
        denominator=time_sig['denominator'],
        clocks_per_click=24,
        notated_32nd_notes_per_beat=8,
        time=0
    ))
    meta_track.append(MetaMessage(
        'key_signature',
        key=f"{key_name}{'m' if key_mode == 'minor' else ''}",
        time=0
    ))
    meta_track.append(MetaMessage('track_name', name='Metadata', time=0))
    meta_track.append(MetaMessage('end_of_track', time=0))

    # Note track
    note_track = MidiTrack()
    mid.tracks.append(note_track)
    note_track.append(MetaMessage('track_name', name='Melody', time=0))

    if notes_detected:
        grid = ticks_per_beat // QUANTIZE_GRID
        events = []

        for (start, end, pitch, velocity) in notes_detected:
            start_tick = int(start * bpm / 60.0 * ticks_per_beat)
            end_tick   = int(end   * bpm / 60.0 * ticks_per_beat)

            # Snap to grid
            start_tick = round(start_tick / grid) * grid
            end_tick   = round(end_tick   / grid) * grid

            # Ensure minimum duration of one grid unit
            if end_tick <= start_tick:
                end_tick = start_tick + grid

            events.append(('note_on',  start_tick, pitch, min(int(velocity), 100)))
            events.append(('note_off', end_tick,   pitch, 0))

        # Sort: by tick, note_off before note_on at same tick
        events.sort(key=lambda x: (x[1], 0 if x[0] == 'note_off' else 1))

        current_tick = 0
        for (etype, tick, pitch, vel) in events:
            delta = tick - current_tick
            note_track.append(Message(etype, note=pitch, velocity=vel, time=max(0, delta)))
            current_tick = tick

    else:
        # Librosa fallback
        pitches, magnitudes = librosa.piptrack(y=y, sr=sr)
        hop = 512
        prev_pitch = None
        prev_tick = 0
        for frame_idx in range(pitches.shape[1]):
            freq_idx = magnitudes[:, frame_idx].argmax()
            freq = pitches[freq_idx, frame_idx]
            if freq > 0:
                midi_pitch = int(np.round(librosa.hz_to_midi(freq)))
                midi_pitch = max(0, min(127, midi_pitch))
                time_sec = frame_idx * hop / sr
                tick = int(time_sec * bpm / 60.0 * ticks_per_beat)
                if midi_pitch != prev_pitch:
                    if prev_pitch is not None:
                        note_track.append(Message('note_off', note=prev_pitch,
                                                  velocity=0, time=max(0, tick - prev_tick)))
                    note_track.append(Message('note_on', note=midi_pitch, velocity=80, time=0))
                    prev_pitch = midi_pitch
                    prev_tick = tick
        if prev_pitch is not None:
            note_track.append(Message('note_off', note=prev_pitch, velocity=0, time=ticks_per_beat))

    note_track.append(MetaMessage('end_of_track', time=0))

    mid.save(output_midi_path)
    results["output"] = output_midi_path
    print(f"  ✅ Saved to: {output_midi_path}", flush=True)
    return results


def infer_time_signature(beat_times, onset_times):
    if len(beat_times) < 4:
        return {"numerator": 4, "denominator": 4}
    beats_3 = 0
    beats_4 = 0
    for i in range(len(beat_times) - 1):
        onsets_in_beat = np.sum(
            (onset_times >= beat_times[i]) & (onset_times < beat_times[i + 1])
        )
        beats_3 += 1 if onsets_in_beat == 3 else 0
        beats_4 += 1 if onsets_in_beat == 4 else 0
    return {"numerator": 3 if beats_3 > beats_4 else 4, "denominator": 4}


def chromagram_key_detect(y, sr):
    import librosa
    chroma = librosa.feature.chroma_cqt(y=y, sr=sr)
    chroma_mean = chroma.mean(axis=1)
    major_profile = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09,
                               2.52, 5.19, 2.39, 3.66, 2.29, 2.88])
    minor_profile = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53,
                               2.54, 4.75, 3.98, 2.69, 3.34, 3.17])
    note_names = ['C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B']
    best_score = -np.inf
    best_key, best_mode = 'C', 'major'
    for i in range(12):
        rotated = np.roll(chroma_mean, -i)
        maj_score = np.corrcoef(rotated, major_profile)[0, 1]
        min_score = np.corrcoef(rotated, minor_profile)[0, 1]
        if maj_score > best_score:
            best_score, best_key, best_mode = maj_score, note_names[i], 'major'
        if min_score > best_score:
            best_score, best_key, best_mode = min_score, note_names[i], 'minor'
    return best_key, best_mode


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Convert audio memo to MIDI")
    parser.add_argument("input",  help="Input audio file (wav, mp3, m4a, aiff)")
    parser.add_argument("output", help="Output MIDI file path")
    args = parser.parse_args()

    if not os.path.exists(args.input):
        print(f"❌ File not found: {args.input}")
        sys.exit(1)

    results = analyze_audio(args.input, args.output)
    print("\n📊 RESULTS JSON:")
    print(json.dumps(results, indent=2))

