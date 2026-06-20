import SwiftUI
import Combine
import AVFoundation
import UniformTypeIdentifiers

@MainActor
class AudioMemoViewModel: ObservableObject {

    // MARK: - Published State
    @Published var state: AppState = .idle
    @Published var isDragTargeted = false
    @Published var analysisProgress: Double = 0
    @Published var statusMessage: String = ""
    @Published var isOverdubbing = false
    @Published var activeResult: AnalysisResult? = nil
    @Published var isEraserMode = false
    @Published var isCountingIn = false
    @Published var countInString = ""

    // Settings
    @Published var quantizeGrid: QuantizeGrid = .eighth
    @Published var restrictToScale = false
    @Published var useManualBPM: Bool = false
    @Published var manualBPM: Int = 120

    // Tap Tempo
    @Published var tapTimes: [Date] = []

    // Playback
    @Published var isPlaying = false
    @Published var playbackTick: Int = 0
    @Published var isClickTrackEnabled = false
    @Published var recentFiles: [URL] = []
    
    // Phase 3 Accuracy Settings
    @Published var isMetronomeDuringRecordingEnabled = false
    @Published var pitchSensitivity: Double = 0.5
    @Published var recordingBeatCount = 0

    init() {
        loadRecentFiles()
        registerNotificationObservers()
    }
    
    private func registerNotificationObservers() {
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("OpenFilePicker"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.openFilePicker()
            }
        }
        
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("AnalyzeFile"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let path = notification.object as? String {
                Task { @MainActor in
                    self?.analyzeAudio(at: URL(fileURLWithPath: path))
                }
            }
        }
    }

    // MARK: - Private
    private var audioRecorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var analysisTask: Task<Void, Never>?
    private var midiPlayer: AVMIDIPlayer?
    private var audioPlayers: [UUID: AVAudioPlayer] = [:]
    private var playbackTimer: AnyCancellable?
    private var recordingMetronomeTimer: AnyCancellable?
    private var overdubBaseResult: AnalysisResult?

    // Sampler for real-time auditory previews
    private var audioEngine = AVAudioEngine()
    private var samplerNode = AVAudioUnitSampler()
    private var isSamplerSetup = false
    private var scalePreviewTask: Task<Void, Never>?
    private var lastClickBeat = -1

    var stateKey: String {
        switch state {
        case .idle:      return "idle"
        case .recording: return "recording"
        case .analyzing: return "analyzing"
        case .done:      return "done"
        case .error:     return "error"
        }
    }

    // MARK: - Tap Tempo

    func registerTap() {
        let now = Date()
        if let last = tapTimes.last, now.timeIntervalSince(last) > 3.0 {
            tapTimes = []
        }
        tapTimes.append(now)
        if tapTimes.count >= 2 {
            let intervals = zip(tapTimes, tapTimes.dropFirst()).map { $1.timeIntervalSince($0) }
            let avg = intervals.reduce(0, +) / Double(intervals.count)
            let bpm = (60.0 / avg).rounded()
            manualBPM = Int(min(240, max(40, bpm)))
            useManualBPM = true
        }
    }

    func resetTap() {
        tapTimes = []
    }

    // MARK: - Recording

    func triggerRecording(isOverdub: Bool, baseResult: AnalysisResult? = nil) {
        self.isOverdubbing = isOverdub
        self.overdubBaseResult = baseResult
        
        let bpm = baseResult?.bpm ?? Double(manualBPM)
        let timeSigStr = baseResult?.timeSignature ?? "4/4"
        let components = timeSigStr.components(separatedBy: "/")
        let numerator = components.first.flatMap(Int.init) ?? 4
        let totalBeats = 2 * numerator
        
        state = .recording
        isCountingIn = true
        
        let interval = 60.0 / bpm
        var countInBeatIndex = 0
        
        self.countInString = "1 . 1"
        self.recordingBeatCount = 1
        self.playClickSound(isDownbeat: true)
        
        recordingMetronomeTimer?.cancel()
        recordingMetronomeTimer = Timer.publish(every: interval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                countInBeatIndex += 1
                
                if countInBeatIndex < totalBeats {
                    let bar = (countInBeatIndex / numerator) + 1
                    let beat = (countInBeatIndex % numerator) + 1
                    self.countInString = "\(bar) . \(beat)"
                    self.recordingBeatCount = countInBeatIndex + 1
                    
                    let isDown = (countInBeatIndex % numerator == 0)
                    self.playClickSound(isDownbeat: isDown)
                } else {
                    self.recordingMetronomeTimer?.cancel()
                    self.recordingMetronomeTimer = nil
                    self.isCountingIn = false
                    self.countInString = ""
                    
                    self.startActualRecording(bpm: bpm, numerator: numerator, interval: interval)
                }
            }
    }

    private func startActualRecording(bpm: Double, numerator: Int, interval: Double) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("memo_\(UUID().uuidString).wav")
        recordingURL = url
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        do {
            audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            audioRecorder?.prepareToRecord()
            audioRecorder?.record()
            
            if isOverdubbing, let baseResult = overdubBaseResult {
                startPlayback(result: baseResult)
            }
            
            recordingBeatCount = 0
            if isMetronomeDuringRecordingEnabled {
                self.playClickSound(isDownbeat: true)
                self.recordingBeatCount = 1
                
                recordingMetronomeTimer = Timer.publish(every: interval, on: .main, in: .common)
                    .autoconnect()
                    .sink { [weak self] _ in
                        guard let self = self else { return }
                        self.playClickSound(isDownbeat: self.recordingBeatCount % numerator == 0)
                        self.recordingBeatCount += 1
                    }
            }
        } catch {
            state = .error("Could not start recording: \(error.localizedDescription)")
        }
    }

    func startRecording() {
        triggerRecording(isOverdub: false)
    }

    func startOverdub(with baseResult: AnalysisResult) {
        triggerRecording(isOverdub: true, baseResult: baseResult)
    }

    func stopRecording() {
        recordingMetronomeTimer?.cancel()
        recordingMetronomeTimer = nil
        recordingBeatCount = 0
        isCountingIn = false
        countInString = ""
        
        if isPlaying {
            stopPlayback()
        }
        
        audioRecorder?.stop()
        audioRecorder = nil
        
        if let url = recordingURL, FileManager.default.fileExists(atPath: url.path) {
            analyzeAudio(at: url)
        } else {
            if isOverdubbing, let base = overdubBaseResult {
                state = .done(base)
                activeResult = base
            } else {
                state = .idle
            }
            isOverdubbing = false
            overdubBaseResult = nil
        }
    }

    // MARK: - File Handling

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .wav, .mp3, .aiff,
                                     UTType(filenameExtension: "m4a") ?? .audio]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            analyzeAudio(at: url)
        }
    }

    func handleDrop(providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            DispatchQueue.main.async { self.analyzeAudio(at: url) }
        }
    }

    // MARK: - Analysis

    func analyzeAudio(at inputURL: URL) {
        addToRecentFiles(url: inputURL)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("output_\(UUID().uuidString).mid")
        state = .analyzing
        analysisProgress = 0
        statusMessage = "Starting analysis..."
        analysisTask = Task {
            await runPythonAnalysis(inputPath: inputURL.path, outputPath: outputURL.path)
        }
    }

    private func runPythonAnalysis(inputPath: String, outputPath: String) async {
        guard let scriptPath = findAnalyzeScript() else {
            state = .error("analyze.py not found.\nExpected at: ~/app_development/AudioMemoToMidiApp/backend/analyze.py")
            return
        }
        guard let pythonPath = findPython() else {
            state = .error("Python 3.11 venv not found.\nRun setup.sh first.")
            return
        }

        print("🏠 Home: \(NSHomeDirectory())")
        print("🐍 Python: \(pythonPath)")
        print("📄 Script: \(scriptPath)")

        // Animate progress while subprocess runs
        let progressTask = Task {
            let stages: [(Double, String)] = [
                (0.15, "🎵 Running pitch detection..."),
                (0.40, "🥁 Detecting BPM & rhythm..."),
                (0.60, "📐 Inferring time signature..."),
                (0.80, "🎼 Detecting key signature..."),
                (0.92, "💾 Writing MIDI file...")
            ]
            for (progress, message) in stages {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                if Task.isCancelled { return }
                await MainActor.run {
                    self.analysisProgress = progress
                    self.statusMessage = message
                }
            }
        }

        // Build CLI args
        var args = [scriptPath, inputPath, outputPath, "--quantize", "\(quantizeGrid.divisor)"]
        if useManualBPM {
            args += ["--bpm", "\(manualBPM)"]
        }
        // Map pitchSensitivity to onset/frame thresholds
        let onsetThreshold = 0.8 - (pitchSensitivity * 0.6)
        let frameThreshold = 0.5 - (pitchSensitivity * 0.35)
        args += ["--onset-threshold", String(format: "%.2f", onsetThreshold),
                 "--frame-threshold", String(format: "%.2f", frameThreshold)]

        // Run subprocess
        let (success, output, errorOutput) = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: pythonPath)
                process.arguments = args

                // Suppress Python/TF warnings from polluting stderr
                var env = ProcessInfo.processInfo.environment
                env["PYTHONWARNINGS"] = "ignore"
                env["TF_CPP_MIN_LOG_LEVEL"] = "3"
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    print("🚀 Running: \(pythonPath) \(args.joined(separator: " "))")
                    try process.run()
                    process.waitUntilExit()
                    let stdout = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let stderr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    continuation.resume(returning: (process.terminationStatus == 0, stdout, stderr))
                } catch {
                    continuation.resume(returning: (false, "", error.localizedDescription))
                }
            }
        }

        progressTask.cancel()

        // Log stderr for debugging only — warnings are expected and harmless
        if !errorOutput.isEmpty {
            print("⚠️ stderr (informational):\n\(errorOutput)")
        }

        guard success else {
            // Filter stderr to only show real errors, not TF/requests warnings
            let realErrors = errorOutput
                .components(separatedBy: "\n")
                .filter { line in
                    let l = line.lowercased()
                    return l.contains("error:") || l.contains("traceback") ||
                           l.contains("exception") || l.contains("no module named")
                }
            let msg = realErrors.isEmpty ? errorOutput : realErrors.joined(separator: "\n")
            isOverdubbing = false
            overdubBaseResult = nil
            state = .error(String(msg.prefix(400)))
            return
        }

        // Parse JSON results
        let jsonString: String
        if let range = output.range(of: "📊 RESULTS JSON:\n") {
            jsonString = String(output[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            isOverdubbing = false
            overdubBaseResult = nil
            state = .error("Could not find results in output.\n\nOutput:\n\(output.prefix(300))")
            return
        }

        guard let data = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            isOverdubbing = false
            overdubBaseResult = nil
            state = .error("Could not parse JSON results.\n\nRaw:\n\(jsonString.prefix(300))")
            return
        }

        let bpm         = json["bpm"] as? Double ?? Double(manualBPM)
        let keyInfo     = json["key"] as? [String: String] ?? [:]
        let timeSig     = json["time_signature"] as? [String: Int] ?? [:]
        let notesJSON   = json["notes"] as? [[String: Any]] ?? []
        let ticksPerBeat = json["ticks_per_beat"] as? Int ?? 480
        let pitchMethod = json["pitch_method"] as? String ?? "unknown"
        let outPath     = json["output"] as? String ?? outputPath

        let notes = notesJSON.compactMap { n -> MIDINote? in
            guard let pitch = n["pitch"] as? Int,
                  let start = n["start_tick"] as? Int,
                  let end = n["end_tick"] as? Int,
                  let vel = n["velocity"] as? Int else { return nil }
            
            let startSec: Double
            if let secVal = n["start_sec"] as? Double {
                startSec = secVal
            } else if let secVal = n["start_sec"] as? Int {
                startSec = Double(secVal)
            } else {
                startSec = Double(start) / (bpm / 60.0 * Double(ticksPerBeat))
            }

            let endSec: Double
            if let secVal = n["end_sec"] as? Double {
                endSec = secVal
            } else if let secVal = n["end_sec"] as? Int {
                endSec = Double(secVal)
            } else {
                endSec = Double(end) / (bpm / 60.0 * Double(ticksPerBeat))
            }
            
            return MIDINote(pitch: pitch, originalPitch: pitch, startTick: start, endTick: end, velocity: vel, startSec: startSec, endSec: endSec)
        }

        if isOverdubbing, var base = overdubBaseResult {
            self.isOverdubbing = false
            self.overdubBaseResult = nil
            
            let layerNum = base.layers.count + 1
            let newLayer = AudioLayer(
                name: "Layer \(layerNum) (Harmony)",
                notes: notes,
                audioURL: URL(fileURLWithPath: inputPath)
            )
            base.layers.append(newLayer)
            
            // Apply scale restrictions and quantization to all layers
            updateNotesTicks(for: &base)
            
            withAnimation {
                self.analysisProgress = 1.0
                self.activeResult = base
                self.state = .done(base)
            }
        } else {
            let initialLayer = AudioLayer(
                name: "Layer 1 (Melody)",
                notes: notes,
                audioURL: URL(fileURLWithPath: inputPath)
            )
            var result = AnalysisResult(
                bpm: bpm.rounded(),
                key: keyInfo["name"] ?? "C",
                mode: keyInfo["mode"] ?? "major",
                timeSignature: "\(timeSig["numerator"] ?? 4)/\(timeSig["denominator"] ?? 4)",
                outputPath: outPath,
                pitchMethod: pitchMethod,
                layers: [initialLayer],
                ticksPerBeat: ticksPerBeat
            )
            
            updateNotesTicks(for: &result)

            withAnimation {
                self.analysisProgress = 1.0
                self.activeResult = result
                self.state = .done(result)
            }
        }
    }

    // MARK: - MIDI & Audio Sync Playback

    func startPlayback(result: AnalysisResult) {
        stopPlayback()
        isPlaying = true
        statusMessage = "Preparing playback..."
        lastClickBeat = -1 // Reset click beat marker
        
        Task {
            let success = await regenerateMIDIFile(for: result)
            guard success else {
                await MainActor.run {
                    self.isPlaying = false
                    self.statusMessage = "Playback prep failed"
                }
                return
            }
            
            await MainActor.run {
                self.statusMessage = ""
                
                // ── Prepare Audio Players for all active unmuted audio layers ──
                self.audioPlayers.values.forEach { $0.stop() }
                self.audioPlayers.removeAll()
                
                for layer in result.layers {
                    if layer.isActive, !layer.isAudioMuted, let audioURL = layer.audioURL {
                        do {
                            let player = try AVAudioPlayer(contentsOf: audioURL)
                            player.prepareToPlay()
                            self.audioPlayers[layer.id] = player
                        } catch {
                            print("Failed to initialize audio player for layer \(layer.name): \(error)")
                        }
                    }
                }
                
                guard FileManager.default.fileExists(atPath: result.outputPath) else {
                    self.isPlaying = false
                    return
                }
                let midiURL = URL(fileURLWithPath: result.outputPath)
                do {
                    self.midiPlayer = try AVMIDIPlayer(contentsOf: midiURL, soundBankURL: nil)
                    self.midiPlayer?.prepareToPlay()
                } catch {
                    print("MIDI playback error: \(error)")
                    self.isPlaying = false
                    return
                }
                
                // Seek players to current position if resuming
                let currentPos = self.midiPlayer?.currentPosition ?? 0
                for player in self.audioPlayers.values {
                    player.currentTime = currentPos
                }
                
                // Play MIDI
                self.midiPlayer?.play(nil)
                
                // Play all audio players in sync
                let hostTime = self.audioPlayers.values.first?.deviceCurrentTime ?? 0
                let syncTime = hostTime + 0.05
                for player in self.audioPlayers.values {
                    player.play(atTime: syncTime)
                }
                
                let ticksPerSecond = result.bpm / 60.0 * Double(result.ticksPerBeat)
                let totalTicks = result.notes.map { $0.endTick }.max() ?? 0
                
                self.playbackTimer = Timer.publish(every: 0.05, on: .main, in: .common)
                    .autoconnect()
                    .sink { [weak self] _ in
                        guard let self = self else { return }
                        let currentTime = self.midiPlayer?.currentPosition ?? 0
                        self.playbackTick = Int(currentTime * ticksPerSecond)
                        
                        // Metronome Click Track Beat Detection
                        let currentBeat = self.playbackTick / result.ticksPerBeat
                        if currentBeat != self.lastClickBeat {
                            self.lastClickBeat = currentBeat
                            if self.isClickTrackEnabled {
                                self.playClickSound(isDownbeat: currentBeat % 4 == 0)
                            }
                        }
                        
                        if self.playbackTick >= totalTicks || self.midiPlayer?.isPlaying == false {
                            self.stopPlayback()
                        }
                    }
            }
        }
    }

    func pausePlayback() {
        midiPlayer?.stop()
        audioPlayers.values.forEach { $0.pause() }
        playbackTimer?.cancel()
        isPlaying = false
    }

    func stopPlayback() {
        midiPlayer?.stop()
        midiPlayer?.currentPosition = 0
        audioPlayers.values.forEach { $0.stop(); $0.currentTime = 0 }
        playbackTimer?.cancel()
        playbackTimer = nil
        isPlaying = false
        playbackTick = 0
    }

    // MARK: - Save

    func saveMIDI(from result: AnalysisResult) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "mid") ?? .data]
        panel.nameFieldStringValue = "memo_output.mid"
        
        if panel.runModal() == .OK, let destURL = panel.url {
            statusMessage = "Saving MIDI..."
            Task {
                let success = await regenerateMIDIFile(for: result)
                await MainActor.run {
                    self.statusMessage = ""
                    if success {
                        try? FileManager.default.removeItem(at: destURL)
                        try? FileManager.default.copyItem(at: URL(fileURLWithPath: result.outputPath), to: destURL)
                    }
                }
            }
        }
    }

    // MARK: - In-Memory Quantization & Fast MIDI Writer

    func updateNotesTicks(for result: inout AnalysisResult) {
        let grid = result.ticksPerBeat / quantizeGrid.divisor
        for idx in 0..<result.layers.count {
            result.layers[idx].notes = result.layers[idx].notes.map { note in
                let rawStartTick = note.startSec * result.bpm / 60.0 * Double(result.ticksPerBeat)
                let rawEndTick = note.endSec * result.bpm / 60.0 * Double(result.ticksPerBeat)
                
                let startTick = Int((rawStartTick / Double(grid)).rounded() * Double(grid))
                var endTick = Int((rawEndTick / Double(grid)).rounded() * Double(grid))
                if endTick <= startTick {
                    endTick = startTick + grid
                }
                
                let targetPitch: Int
                if restrictToScale {
                    targetPitch = snapPitchToScale(pitch: note.originalPitch, key: result.key, mode: result.mode)
                } else {
                    targetPitch = note.originalPitch
                }
                
                return MIDINote(
                    pitch: targetPitch,
                    originalPitch: note.originalPitch,
                    startTick: startTick,
                    endTick: endTick,
                    velocity: note.velocity,
                    startSec: note.startSec,
                    endSec: note.endSec
                )
            }
        }
    }

    private func rootIndex(for key: String) -> Int {
        let keys = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        if let idx = keys.firstIndex(of: key) {
            return idx
        }
        let fallbacks = [
            "Db": 1, "D#": 3, "Gb": 6, "G#": 8, "A#": 10
        ]
        return fallbacks[key] ?? 0
    }

    func snapPitchToScale(pitch: Int, key: String, mode: String) -> Int {
        let root = rootIndex(for: key)
        let intervals = mode.lowercased() == "major"
            ? [0, 2, 4, 5, 7, 9, 11]
            : [0, 2, 3, 5, 7, 8, 10]
        
        let rel = ((pitch - root) % 12 + 12) % 12
        if intervals.contains(rel) {
            return pitch
        }
        
        var offset = 1
        while offset < 12 {
            let up = pitch + offset
            let down = pitch - offset
            
            let upRel = ((up - root) % 12 + 12) % 12
            let downRel = ((down - root) % 12 + 12) % 12
            
            let upValid = intervals.contains(upRel)
            let downValid = intervals.contains(downRel)
            
            if upValid && downValid {
                return max(0, min(127, up))
            } else if upValid {
                return max(0, min(127, up))
            } else if downValid {
                return max(0, min(127, down))
            }
            offset += 1
        }
        return max(0, min(127, pitch))
    }

    func regenerateMIDIFile(for result: AnalysisResult) async -> Bool {
        guard let scriptPath = findAnalyzeScript(),
              let pythonPath = findPython() else {
            return false
        }
        
        let tempJsonURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("midi_data_\(UUID().uuidString).json")
        
        var notesArray: [[String: Any]] = []
        for note in result.notes {
            notesArray.append([
                "pitch": note.pitch,
                "start_tick": note.startTick,
                "end_tick": note.endTick,
                "velocity": note.velocity
            ])
        }
        
        let payload: [String: Any] = [
            "bpm": result.bpm,
            "key_name": result.key,
            "key_mode": result.mode,
            "time_signature": result.timeSignature,
            "ticks_per_beat": result.ticksPerBeat,
            "notes": notesArray
        ]
        
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: .prettyPrinted) else {
            return false
        }
        
        do {
            try jsonData.write(to: tempJsonURL)
        } catch {
            print("Failed to write temporary JSON: \(error)")
            return false
        }
        
        let args = [scriptPath, "--write-midi-json", tempJsonURL.path, result.outputPath]
        
        let success = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: pythonPath)
                process.arguments = args
                
                var env = ProcessInfo.processInfo.environment
                env["PYTHONWARNINGS"] = "ignore"
                process.environment = env
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    continuation.resume(returning: process.terminationStatus == 0)
                } catch {
                    print("Subprocess error: \(error)")
                    continuation.resume(returning: false)
                }
            }
        }
        
        try? FileManager.default.removeItem(at: tempJsonURL)
        return success
    }

    // MARK: - Recently Opened Files Management

    func loadRecentFiles() {
        let paths = UserDefaults.standard.stringArray(forKey: "recentFiles") ?? []
        let urls = paths.map { URL(fileURLWithPath: $0) }
        // Filter out files that no longer exist
        let existingUrls = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        self.recentFiles = existingUrls
        
        // Update storage if any dead links were removed
        if existingUrls.count != paths.count {
            UserDefaults.standard.set(existingUrls.map { $0.path }, forKey: "recentFiles")
        }
    }

    func addToRecentFiles(url: URL) {
        var recents = UserDefaults.standard.stringArray(forKey: "recentFiles") ?? []
        let path = url.path
        if let idx = recents.firstIndex(of: path) {
            recents.remove(at: idx)
        }
        recents.insert(path, at: 0)
        // Keep the 5 most recent files
        if recents.count > 5 {
            recents = Array(recents.prefix(5))
        }
        UserDefaults.standard.set(recents, forKey: "recentFiles")
        loadRecentFiles()
    }

    func locateInFinder(url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func deleteRecentFile(url: URL) {
        // Remove file from disk
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            print("Failed to delete file from disk: \(error)")
        }
        
        // Remove from recent files list
        var recents = UserDefaults.standard.stringArray(forKey: "recentFiles") ?? []
        if let idx = recents.firstIndex(of: url.path) {
            recents.remove(at: idx)
            UserDefaults.standard.set(recents, forKey: "recentFiles")
        }
        loadRecentFiles()
    }

    // MARK: - Auditory Previews & Sampler Setup

    private func setupSamplerIfNeeded() {
        if !isSamplerSetup {
            audioEngine.attach(samplerNode)
            audioEngine.connect(samplerNode, to: audioEngine.mainMixerNode, format: nil)
            
            do {
                let dlsURL = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")
                try samplerNode.loadSoundBankInstrument(at: dlsURL, program: 0, bankMSB: 0x79, bankLSB: 0)
                isSamplerSetup = true
            } catch {
                print("Failed to load instrument: \(error)")
            }
        }
        
        if !audioEngine.isRunning {
            do {
                try audioEngine.start()
            } catch {
                print("Failed to start audio engine: \(error)")
            }
        }
    }

    func playSingleNote(pitch: Int) {
        setupSamplerIfNeeded()
        scalePreviewTask?.cancel() // Cancel any scale previews playing
        
        samplerNode.startNote(UInt8(pitch), withVelocity: 95, onChannel: 0)
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms note duration
            samplerNode.stopNote(UInt8(pitch), onChannel: 0)
        }
    }

    func playClickSound(isDownbeat: Bool) {
        setupSamplerIfNeeded()
        // Use a high-pitched sharp piano key for metronome woodblock approximation
        let pitch = isDownbeat ? 96 : 84
        samplerNode.startNote(UInt8(pitch), withVelocity: 110, onChannel: 0)
        Task {
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms click duration
            samplerNode.stopNote(UInt8(pitch), onChannel: 0)
        }
    }

    func previewScale(key: String, mode: String) {
        setupSamplerIfNeeded()
        scalePreviewTask?.cancel() // Cancel active previews
        
        let keys = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        guard let rootIdx = keys.firstIndex(of: key) else { return }
        let basePitch = 60 + rootIdx // Middle C + transpose offset
        
        let intervals = mode.lowercased() == "major"
            ? [0, 2, 4, 5, 7, 9, 11, 12]
            : [0, 2, 3, 5, 7, 8, 10, 12]
        
        scalePreviewTask = Task {
            for interval in intervals {
                if Task.isCancelled { break }
                let pitch = basePitch + interval
                samplerNode.startNote(UInt8(pitch), withVelocity: 90, onChannel: 0)
                try? await Task.sleep(nanoseconds: 200_000_000) // 200ms per note
                samplerNode.stopNote(UInt8(pitch), onChannel: 0)
            }
        }
    }

    func reset() {
        stopPlayback()
        analysisTask?.cancel()
        isOverdubbing = false
        overdubBaseResult = nil
        activeResult = nil
        isEraserMode = false
        state = .idle
        analysisProgress = 0
        statusMessage = ""
        tapTimes = []
    }

    func deleteNote(noteId: UUID) {
        guard var result = activeResult else { return }
        for i in 0..<result.layers.count {
            if let idx = result.layers[i].notes.firstIndex(where: { $0.id == noteId }) {
                result.layers[i].notes.remove(at: idx)
                break
            }
        }
        updateNotesTicks(for: &result)
        activeResult = result
        
        // Restart MIDI player dynamically to pick up notes deletion
        if isPlaying {
            let currentPos = midiPlayer?.currentPosition ?? 0
            Task {
                let success = await regenerateMIDIFile(for: result)
                if success && isPlaying {
                    await MainActor.run {
                        do {
                            let midiURL = URL(fileURLWithPath: result.outputPath)
                            self.midiPlayer = try AVMIDIPlayer(contentsOf: midiURL, soundBankURL: nil)
                            self.midiPlayer?.prepareToPlay()
                            self.midiPlayer?.currentPosition = currentPos
                            self.midiPlayer?.play(nil)
                        } catch {
                            print("Failed to restart MIDI player: \(error)")
                        }
                    }
                }
            }
        }
    }

    func toggleAudioMute(layerId: UUID) {
        guard var result = activeResult else { return }
        if let idx = result.layers.firstIndex(where: { $0.id == layerId }) {
            result.layers[idx].isAudioMuted.toggle()
            let isMuted = result.layers[idx].isAudioMuted
            
            if let player = audioPlayers[layerId] {
                player.volume = isMuted ? 0.0 : 1.0
            } else if !isMuted, let audioURL = result.layers[idx].audioURL {
                do {
                    let player = try AVAudioPlayer(contentsOf: audioURL)
                    player.prepareToPlay()
                    player.currentTime = midiPlayer?.currentPosition ?? 0
                    audioPlayers[layerId] = player
                    if isPlaying {
                        player.play()
                    }
                } catch {
                    print("Failed to start audio playback: \(error)")
                }
            }
            activeResult = result
        }
    }

    func toggleMidiMute(layerId: UUID) {
        guard var result = activeResult else { return }
        if let idx = result.layers.firstIndex(where: { $0.id == layerId }) {
            result.layers[idx].isMidiMuted.toggle()
            updateNotesTicks(for: &result)
            activeResult = result
            
            if isPlaying {
                let currentPos = midiPlayer?.currentPosition ?? 0
                Task {
                    let success = await regenerateMIDIFile(for: result)
                    if success && isPlaying {
                        await MainActor.run {
                            do {
                                let midiURL = URL(fileURLWithPath: result.outputPath)
                                self.midiPlayer = try AVMIDIPlayer(contentsOf: midiURL, soundBankURL: nil)
                                self.midiPlayer?.prepareToPlay()
                                self.midiPlayer?.currentPosition = currentPos
                                self.midiPlayer?.play(nil)
                            } catch {
                                print("Failed to restart MIDI player: \(error)")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Path Resolution

    private func findAnalyzeScript() -> String? {
        let home = NSHomeDirectory()
        let appDir = (Bundle.main.bundlePath as NSString).deletingLastPathComponent
        let candidates: [String?] = [
            Bundle.main.path(forResource: "analyze", ofType: "py"),
            "\(home)/app_development/AudioMemoToMidiApp/backend/analyze.py",
            "\(appDir)/backend/analyze.py",
            "\(appDir)/analyze.py"
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0) }
    }

    private func findPython() -> String? {
        let candidates = [
            "/Users/prasadv/app_development/AudioMemoToMidiApp/venv/bin/python3.11",
            "/Users/prasadv/app_development/AudioMemoToMidiApp/venv/bin/python3",
            "/opt/homebrew/opt/python@3.11/bin/python3.11",
            "/opt/homebrew/opt/python@3.11/bin/python3",
            "/opt/homebrew/bin/python3"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }
}
