import SwiftUI
import Combine
import AVFoundation
import UniformTypeIdentifiers

@MainActor
class AudioMemoViewModel: ObservableObject {
    @Published var state: AppState = .idle
    @Published var isDragTargeted = false
    @Published var analysisProgress: Double = 0
    @Published var statusMessage: String = "Initializing..."

    // Unique key for animation triggers
    var stateKey: String {
        switch state {
        case .idle: return "idle"
        case .recording: return "recording"
        case .analyzing: return "analyzing"
        case .done: return "done"
        case .error: return "error"
        }
    }

    private var audioRecorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var analysisTask: Task<Void, Never>?

    // MARK: - Recording

    func startRecording() {
        let tmpDir = FileManager.default.temporaryDirectory
        let url = tmpDir.appendingPathComponent("memo_\(UUID().uuidString).wav")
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
            state = .recording
        } catch {
            state = .error("Could not start recording: \(error.localizedDescription)")
        }
    }

    func stopRecording() {
        audioRecorder?.stop()
        audioRecorder = nil
        if let url = recordingURL {
            analyzeAudio(at: url)
        }
    }

    // MARK: - File Picker

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .wav, .mp3, .aiff,
                                     UTType(filenameExtension: "m4a") ?? .audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            analyzeAudio(at: url)
        }
    }

    // MARK: - Drag & Drop

    func handleDrop(providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }

        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            DispatchQueue.main.async {
                self.analyzeAudio(at: url)
            }
        }
    }

    // MARK: - Analysis

    func analyzeAudio(at inputURL: URL) {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("output_\(UUID().uuidString).mid")

        state = .analyzing
        analysisProgress = 0
        statusMessage = "Starting analysis..."

        analysisTask = Task {
            await runPythonAnalysis(inputPath: inputURL.path,
                                    outputPath: outputURL.path)
        }
    }

    private func runPythonAnalysis(inputPath: String, outputPath: String) async {
        // Find the analyze.py script relative to the app bundle
        print("🏠 Home dir: \(NSHomeDirectory())")
        print("🐍 Python found: \(findPython() ?? "NONE")")
        print("📄 Script found: \(findAnalyzeScript() ?? "NONE")")
        let scriptPath = findAnalyzeScript()
        guard let scriptPath = scriptPath else {
            state = .error("""
                analyze.py not found.
                Place it at: ~/AudioMemoToMIDI/backend/analyze.py
                or bundle it in the app's Resources folder.
                """)
            return
        }

        // Find Python
        let pythonPath = findPython()
        guard let pythonPath = pythonPath else {
            state = .error("""
                Python 3 not found.
                Install from python.org or via Homebrew: brew install python
                """)
            return
        }

        // Simulate progress updates while the subprocess runs
        let progressTask = Task {
            let stages: [(Double, String)] = [
                (0.15, "🎵 Running pitch detection..."),
                (0.40, "🥁 Detecting BPM & rhythm..."),
                (0.60, "📐 Inferring time signature..."),
                (0.80, "🎼 Detecting key signature..."),
                (0.92, "💾 Writing MIDI file...")
            ]
            for (progress, message) in stages {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if Task.isCancelled { return }
                await MainActor.run {
                    self.analysisProgress = progress
                    self.statusMessage = message
                }
            }
        }

        // Run the subprocess
        let result = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: pythonPath)
                process.arguments = [scriptPath, inputPath, outputPath]

                let pipe = Pipe()
                let errorPipe = Pipe()
                process.standardOutput = pipe
                process.standardError = errorPipe

                var output = ""
                var errorOutput = ""

                do {
                    try process.run()
                    process.waitUntilExit()
                    output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                                    encoding: .utf8) ?? ""
                    errorOutput = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(),
                                        encoding: .utf8) ?? ""
                } catch {
                    continuation.resume(returning: (false, "", error.localizedDescription))
                    return
                }

                let success = process.terminationStatus == 0
                continuation.resume(returning: (success, output, errorOutput))
            }
        }

        progressTask.cancel()

        let (success, output, errorOutput) = result

        if success {
            // Parse JSON from output
            if let jsonRange = output.range(of: "📊 RESULTS JSON:\n") {
                let jsonString = String(output[jsonRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let data = jsonString.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {

                    let bpm = json["bpm"] as? Double ?? 120
                    let keyInfo = json["key"] as? [String: String] ?? [:]
                    let keyName = keyInfo["name"] ?? "C"
                    let keyMode = keyInfo["mode"] ?? "major"
                    let timeSig = json["time_signature"] as? [String: Int] ?? [:]
                    let num = timeSig["numerator"] ?? 4
                    let den = timeSig["denominator"] ?? 4
                    let pitchMethod = json["pitch_method"] as? String ?? "unknown"
                    let outPath = json["output"] as? String ?? outputPath

                    let analysisResult = AnalysisResult(
                        bpm: bpm,
                        key: keyName,
                        mode: keyMode,
                        timeSignature: "\(num)/\(den)",
                        outputPath: outPath,
                        pitchMethod: pitchMethod
                    )

                    withAnimation {
                        self.analysisProgress = 1.0
                        self.state = .done(analysisResult)
                    }
                    return
                }
            }
            // Fallback if JSON parse fails but process succeeded
            withAnimation {
                self.analysisProgress = 1.0
                self.state = .done(AnalysisResult(
                    bpm: 120, key: "C", mode: "major",
                    timeSignature: "4/4",
                    outputPath: outputPath,
                    pitchMethod: "unknown"
                ))
            }
        } else {
            let msg = errorOutput.isEmpty ? "Python script failed with no error output." : errorOutput
            state = .error(sanitizeError(msg))
        }
    }

    // MARK: - Save MIDI

    func saveMIDI(from sourcePath: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "mid") ?? .data]
        panel.nameFieldStringValue = "memo_output.mid"
        panel.title = "Save MIDI File"

        if panel.runModal() == .OK, let destURL = panel.url {
            try? FileManager.default.copyItem(
                at: URL(fileURLWithPath: sourcePath),
                to: destURL
            )
        }
    }

    // MARK: - Helpers

    func reset() {
        analysisTask?.cancel()
        state = .idle
        analysisProgress = 0
        statusMessage = ""
    }

    private func findAnalyzeScript() -> String? {
        let home = NSHomeDirectory()
        let bundlePath = Bundle.main.bundlePath
        let appDir = (bundlePath as NSString).deletingLastPathComponent

        let candidates: [String?] = [
            // 1. Bundled inside the .app Resources (for distribution)
            Bundle.main.path(forResource: "analyze", ofType: "py"),
            // 2. Standard project location (development default)
            "\(home)/AudioMemoToMIDI/backend/analyze.py",
            // 3. Sibling to wherever the .app lives
            "\(appDir)/backend/analyze.py",
            // 4. Same folder as the .app
            "\(appDir)/analyze.py",
        ]

        for path in candidates {
            if let p = path, FileManager.default.fileExists(atPath: p) {
                return p
            }
        }
        return nil
    }

    private func findPython() -> String? {

        // Priority: venv from setup.sh first, then Homebrew, then system Python
        let candidates = [
            // Use the venv python directly — it has all packages installed
            "/Users/prasadv/app_development/AudioMemoToMidiApp/venv/bin/python3.11",
            "/Users/prasadv/app_development/AudioMemoToMidiApp/venv/bin/python3",
            // Fallbacks only if venv not found
            "/opt/homebrew/opt/python@3.11/bin/python3.11",
            "/opt/homebrew/bin/python3",
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    private func sanitizeError(_ raw: String) -> String {
        // Extract the most useful part of Python tracebacks
        let lines = raw.components(separatedBy: "\n")
        if let lastError = lines.filter({ $0.hasPrefix("Error:") || $0.hasPrefix("ModuleNotFoundError") }).last {
            return lastError + "\n\nRun setup.sh to install dependencies."
        }
        return String(raw.prefix(300))
    }
}

