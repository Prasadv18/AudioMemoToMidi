import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import Combine
// MARK: - Data Models

struct AnalysisResult: Identifiable {
    let id = UUID()
    let bpm: Double
    let key: String
    let mode: String
    let timeSignature: String
    let outputPath: String
    let pitchMethod: String
}

enum AppState {
    case idle
    case recording
    case analyzing
    case done(AnalysisResult)
    case error(String)
}

// MARK: - Main View

struct ContentView: View {
    @StateObject private var viewModel = AudioMemoViewModel()

    var body: some View {
        ZStack {
            // Background
            LinearGradient(
                colors: [Color(hex: "0D0D0F"), Color(hex: "111318")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HeaderView()
                    .padding(.top, 40)

                Spacer()

                // Center content changes with state
                Group {
                    switch viewModel.state {
                    case .idle:
                        IdleView(viewModel: viewModel)
                    case .recording:
                        RecordingView(viewModel: viewModel)
                    case .analyzing:
                        AnalyzingView(progress: viewModel.analysisProgress,
                                     status: viewModel.statusMessage)
                    case .done(let result):
                        ResultView(result: result, viewModel: viewModel)
                    case .error(let msg):
                        ErrorView(message: msg) { viewModel.reset() }
                    }
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: viewModel.stateKey)

                Spacer()

                FooterView()
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 40)
        }
        .frame(minWidth: 600, idealWidth: 680, maxWidth: 800,
               minHeight: 520, idealHeight: 580, maxHeight: 700)
        .onDrop(of: [.audio, .fileURL], isTargeted: $viewModel.isDragTargeted) { providers in
            viewModel.handleDrop(providers: providers)
            return true
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .stroke(
                    viewModel.isDragTargeted
                        ? Color(hex: "5E6AD2").opacity(0.8)
                        : Color.clear,
                    lineWidth: 3
                )
                .animation(.easeInOut(duration: 0.2), value: viewModel.isDragTargeted)
        )
    }
}

// MARK: - Header

struct HeaderView: View {
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.and.mic")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(
                        LinearGradient(colors: [Color(hex: "5E6AD2"), Color(hex: "9B7FE8")],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                Text("MEMO TO MIDI")
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .tracking(4)
                    .foregroundColor(.white)
            }
            Text("Hum it. Tap it. Get MIDI.")
                .font(.system(size: 12, weight: .regular))
                .tracking(1.5)
                .foregroundColor(Color(hex: "6B7280"))
        }
    }
}

// MARK: - Idle View

struct IdleView: View {
    @ObservedObject var viewModel: AudioMemoViewModel
    @State private var isHoveringRecord = false
    @State private var isHoveringFile = false

    var body: some View {
        VStack(spacing: 32) {
            // Drop zone / main CTA
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color(hex: "1A1B23"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color(hex: "2A2B38"), Color(hex: "3A3B4E")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
                    .frame(width: 380, height: 180)

                VStack(spacing: 12) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 32, weight: .ultraLight))
                        .foregroundColor(Color(hex: "4B5563"))

                    Text("Drop an audio file here")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Color(hex: "6B7280"))

                    Text("WAV · MP3 · M4A · AIFF")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .tracking(2)
                        .foregroundColor(Color(hex: "374151"))
                }
            }

            HStack(spacing: 16) {
                // Record button
                Button(action: { viewModel.startRecording() }) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color(hex: "EF4444"))
                            .frame(width: 8, height: 8)
                        Text("Record")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(
                        isHoveringRecord
                            ? Color(hex: "2A1F1F")
                            : Color(hex: "1E1B1B")
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color(hex: "3D2424"), lineWidth: 1)
                    )
                    .cornerRadius(10)
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .onHover { isHoveringRecord = $0 }

                Text("or")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: "4B5563"))

                // Open file button
                Button(action: { viewModel.openFilePicker() }) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                        Text("Open File")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(
                        isHoveringFile
                            ? Color(hex: "1E1F2E")
                            : Color(hex: "191A28")
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color(hex: "2D2E45"), lineWidth: 1)
                    )
                    .cornerRadius(10)
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .onHover { isHoveringFile = $0 }
            }
        }
    }
}

// MARK: - Recording View

struct RecordingView: View {
    @ObservedObject var viewModel: AudioMemoViewModel
    @State private var pulseScale: CGFloat = 1.0
    @State private var elapsed: TimeInterval = 0
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var formattedTime: String {
        let s = Int(elapsed)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var body: some View {
        VStack(spacing: 36) {
            // Pulsing record indicator
            ZStack {
                Circle()
                    .fill(Color(hex: "EF4444").opacity(0.1))
                    .frame(width: 120, height: 120)
                    .scaleEffect(pulseScale)
                    .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true),
                               value: pulseScale)

                Circle()
                    .fill(Color(hex: "EF4444").opacity(0.2))
                    .frame(width: 90, height: 90)

                Circle()
                    .fill(Color(hex: "EF4444"))
                    .frame(width: 64, height: 64)

                Image(systemName: "waveform")
                    .font(.system(size: 22, weight: .light))
                    .foregroundColor(.white)
            }
            .onAppear { pulseScale = 1.15 }

            VStack(spacing: 8) {
                Text("Recording...")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)

                Text(formattedTime)
                    .font(.system(size: 28, weight: .thin, design: .monospaced))
                    .foregroundColor(Color(hex: "EF4444"))
                    .onReceive(timer) { _ in elapsed += 0.1 }

                Text("Hum your melody or tap your rhythm")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: "6B7280"))
            }

            Button(action: { viewModel.stopRecording() }) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(.white)
                        .frame(width: 10, height: 10)
                    Text("Stop & Convert")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 13)
                .background(Color(hex: "1E1B1B"))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color(hex: "EF4444").opacity(0.4), lineWidth: 1)
                )
                .cornerRadius(10)
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Analyzing View

struct AnalyzingView: View {
    let progress: Double
    let status: String

    var body: some View {
        VStack(spacing: 28) {
            // Animated waveform bars
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<12, id: \.self) { i in
                    WaveformBar(index: i)
                }
            }
            .frame(height: 60)

            VStack(spacing: 12) {
                Text(status)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(Color(hex: "9CA3AF"))
                    .animation(.none)

                // Progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: "1F2937"))
                            .frame(height: 3)

                        RoundedRectangle(cornerRadius: 2)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "5E6AD2"), Color(hex: "9B7FE8")],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * progress, height: 3)
                            .animation(.easeInOut(duration: 0.4), value: progress)
                    }
                }
                .frame(width: 280, height: 3)
            }
        }
    }
}

struct WaveformBar: View {
    let index: Int
    @State private var height: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(
                LinearGradient(
                    colors: [Color(hex: "5E6AD2"), Color(hex: "9B7FE8")],
                    startPoint: .bottom,
                    endPoint: .top
                )
            )
            .frame(width: 4, height: height)
            .onAppear {
                let delay = Double(index) * 0.07
                withAnimation(
                    .easeInOut(duration: 0.5 + Double(index) * 0.05)
                    .repeatForever(autoreverses: true)
                    .delay(delay)
                ) {
                    height = CGFloat.random(in: 12...55)
                }
            }
    }
}

// MARK: - Result View

struct ResultView: View {
    let result: AnalysisResult
    @ObservedObject var viewModel: AudioMemoViewModel
    @State private var isCopied = false
    @State private var showSavePanel = false

    var body: some View {
        VStack(spacing: 28) {
            // Success indicator
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(Color(hex: "34D399"))
                Text("Conversion Complete")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
            }

            // Stats grid
            HStack(spacing: 16) {
                StatCard(label: "BPM", value: String(format: "%.1f", result.bpm),
                         icon: "metronome")
                StatCard(label: "KEY", value: "\(result.key) \(result.mode)",
                         icon: "music.note")
                StatCard(label: "TIME", value: result.timeSignature,
                         icon: "timer")
            }

            // Actions
            HStack(spacing: 12) {
                // Save MIDI
                Button(action: { viewModel.saveMIDI(from: result.outputPath) }) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 12))
                        Text("Save MIDI")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: "5E6AD2"), Color(hex: "4A56BF")],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .cornerRadius(10)
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)

                // Reveal in Finder
                Button(action: {
                    NSWorkspace.shared.selectFile(result.outputPath, inFileViewerRootedAtPath: "")
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 12))
                        Text("Show in Finder")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(Color(hex: "1A1B23"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color(hex: "2D2E45"), lineWidth: 1)
                    )
                    .cornerRadius(10)
                    .foregroundColor(Color(hex: "9CA3AF"))
                }
                .buttonStyle(.plain)

                // Convert another
                Button(action: { viewModel.reset() }) {
                    Text("Convert Another")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color(hex: "6B7280"))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.plain)
            }

            // Method note
            Text("Pitch: \(result.pitchMethod == "basic_pitch" ? "Basic Pitch Neural Model" : "librosa fallback")")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(Color(hex: "374151"))
        }
    }
}

struct StatCard: View {
    let label: String
    let value: String
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .light))
                .foregroundColor(Color(hex: "5E6AD2"))

            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundColor(.white)

            Text(label)
                .font(.system(size: 9, weight: .medium))
                .tracking(2)
                .foregroundColor(Color(hex: "6B7280"))
        }
        .frame(width: 110, height: 90)
        .background(Color(hex: "13141C"))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(hex: "1F2130"), lineWidth: 1)
        )
        .cornerRadius(12)
    }
}

// MARK: - Error View

struct ErrorView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36, weight: .ultraLight))
                .foregroundColor(Color(hex: "F59E0B"))

            VStack(spacing: 8) {
                Text("Analysis Failed")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Text(message)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Color(hex: "6B7280"))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            Button(action: onRetry) {
                Text("Try Again")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 11)
                    .background(Color(hex: "1A1B23"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color(hex: "2D2E45"), lineWidth: 1)
                    )
                    .cornerRadius(10)
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Footer

struct FooterView: View {
    var body: some View {
        Text("Powered by Basic Pitch · librosa · music21 · mido")
            .font(.system(size: 10))
            .tracking(0.5)
            .foregroundColor(Color(hex: "374151"))
    }
}

// MARK: - Color Extension

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB,
                  red: Double(r) / 255,
                  green: Double(g) / 255,
                  blue: Double(b) / 255,
                  opacity: Double(a) / 255)
    }
}

// MARK: - Preview

#Preview {
    ContentView()
}
