import SwiftUI
import Combine
import AVFoundation
import UniformTypeIdentifiers

// MARK: - Main View

struct ContentView: View {
    @StateObject private var viewModel = AudioMemoViewModel()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "0D0D0F"), Color(hex: "111318")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HeaderView()
                    .padding(.top, 28)

                Spacer()

                Group {
                    switch viewModel.state {
                    case .idle:
                        IdleView(viewModel: viewModel)
                    case .recording:
                        if viewModel.isOverdubbing {
                            ResultView(viewModel: viewModel)
                        } else {
                            RecordingView(viewModel: viewModel)
                        }
                    case .analyzing:
                        AnalyzingView(progress: viewModel.analysisProgress,
                                      status: viewModel.statusMessage)
                    case .done:
                        ResultView(viewModel: viewModel)
                    case .error(let msg):
                        ErrorView(message: msg) { viewModel.reset() }
                    }
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: viewModel.stateKey)

                Spacer()

                FooterView()
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 32)
        }
        .frame(minWidth: 900, idealWidth: 1000, maxWidth: 1200,
               minHeight: 640, idealHeight: 720, maxHeight: 900)
        .onDrop(of: [.audio, .fileURL], isTargeted: $viewModel.isDragTargeted) { providers in
            viewModel.handleDrop(providers: providers)
            return true
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .stroke(viewModel.isDragTargeted ? Color(hex: "5E6AD2").opacity(0.8) : Color.clear, lineWidth: 3)
                .animation(.easeInOut(duration: 0.2), value: viewModel.isDragTargeted)
        )
    }
}

// MARK: - Header

struct HeaderView: View {
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.and.mic")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: "5E6AD2"), Color(hex: "9B7FE8")],
                                                   startPoint: .leading, endPoint: .trailing))
                Text("MEMO TO MIDI")
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .tracking(4)
                    .foregroundColor(.white)
            }
            Text("Hum it. Tap it. Get MIDI.")
                .font(.system(size: 11, weight: .regular))
                .tracking(1.5)
                .foregroundColor(Color(hex: "6B7280"))
        }
    }
}

// MARK: - Idle View

struct IdleView: View {
    @ObservedObject var viewModel: AudioMemoViewModel

    var body: some View {
        VStack(spacing: 24) {
            // Settings row
            HStack(spacing: 20) {
                // Quantize picker
                VStack(alignment: .leading, spacing: 5) {
                    Text("QUANTIZE")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                    Picker("", selection: $viewModel.quantizeGrid) {
                        ForEach(QuantizeGrid.allCases, id: \.self) { g in
                            Text(g.rawValue).tag(g)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }

                Spacer()

                // Diatonic Snap
                VStack(alignment: .leading, spacing: 5) {
                    Text("DIATONIC SNAP")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                    Toggle("", isOn: $viewModel.restrictToScale)
                        .toggleStyle(.switch)
                        .scaleEffect(0.7)
                        .frame(height: 22)
                }

                Spacer()

                // Pitch Sensitivity Slider
                VStack(alignment: .leading, spacing: 5) {
                    Text("PITCH SENSITIVITY")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "5E6AD2"))
                        Slider(value: $viewModel.pitchSensitivity, in: 0.0...1.0)
                            .frame(width: 120)
                        Text(String(format: "%.0f%%", viewModel.pitchSensitivity * 100))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                            .frame(width: 38, alignment: .trailing)
                    }
                }

                Spacer()

                // Manual BPM override
                VStack(alignment: .trailing, spacing: 5) {
                    Text("MANUAL BPM")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                    HStack(spacing: 8) {
                        Toggle("", isOn: $viewModel.useManualBPM)
                            .toggleStyle(.switch)
                            .scaleEffect(0.7)
                        if viewModel.useManualBPM {
                            HStack(spacing: 6) {
                                Button(action: { viewModel.manualBPM = max(40, viewModel.manualBPM - 1) }) {
                                    Image(systemName: "minus")
                                        .font(.system(size: 10))
                                        .frame(width: 22, height: 22)
                                        .background(Color(hex: "1F2130"))
                                        .cornerRadius(5)
                                        .foregroundColor(.white)
                                }
                                .buttonStyle(.plain)
                                Text("\(viewModel.manualBPM)")
                                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                                    .frame(minWidth: 36)
                                Button(action: { viewModel.manualBPM = min(240, viewModel.manualBPM + 1) }) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 10))
                                        .frame(width: 22, height: 22)
                                        .background(Color(hex: "1F2130"))
                                        .cornerRadius(5)
                                        .foregroundColor(.white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)

            // Drop zone
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(hex: "1A1B23"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(
                                LinearGradient(colors: [Color(hex: "2A2B38"), Color(hex: "3A3B4E")],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 1
                            )
                    )
                    .frame(height: 140)

                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 28, weight: .ultraLight))
                        .foregroundColor(Color(hex: "4B5563"))
                    Text("Drop an audio file here")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color(hex: "6B7280"))
                    Text("WAV · MP3 · M4A · AIFF")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .tracking(2)
                        .foregroundColor(Color(hex: "374151"))
                }
            }

            // Action buttons
            HStack(spacing: 14) {
                // Record button & Metronome Toggle
                HStack(spacing: 8) {
                    Button(action: { viewModel.startRecording() }) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: "EF4444")).frame(width: 8, height: 8)
                            Text("Record")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 22).padding(.vertical, 11)
                        .background(Color(hex: "1E1B1B"))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: "3D2424"), lineWidth: 1))
                        .cornerRadius(9).foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    
                    // Metronome during recording toggle
                    Button(action: {
                        viewModel.isMetronomeDuringRecordingEnabled.toggle()
                    }) {
                        Image(systemName: viewModel.isMetronomeDuringRecordingEnabled ? "metronome.fill" : "metronome")
                            .font(.system(size: 12))
                            .foregroundColor(viewModel.isMetronomeDuringRecordingEnabled ? Color(hex: "EF4444") : Color(hex: "6B7280"))
                            .frame(width: 32, height: 32)
                            .background(Color(hex: "1E1B1B"))
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(viewModel.isMetronomeDuringRecordingEnabled ? Color(hex: "EF4444").opacity(0.6) : Color(hex: "2D2E45"), lineWidth: 1))
                            .cornerRadius(9)
                    }
                    .buttonStyle(.plain)
                    .help("Play Metronome click track during recording")
                }

                Text("or").font(.system(size: 11)).foregroundColor(Color(hex: "4B5563"))

                // Open file
                Button(action: { viewModel.openFilePicker() }) {
                    HStack(spacing: 7) {
                        Image(systemName: "folder").font(.system(size: 11))
                        Text("Open File").font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 22).padding(.vertical, 11)
                    .background(Color(hex: "191A28"))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: "2D2E45"), lineWidth: 1))
                    .cornerRadius(9).foregroundColor(.white)
                }
                .buttonStyle(.plain)

                Spacer()

                // Tap Tempo
                TapTempoButton(viewModel: viewModel)
            }
            
            // Metronome bleed warning
            if viewModel.isMetronomeDuringRecordingEnabled {
                HStack(spacing: 6) {
                    Image(systemName: "headphones")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "EF4444"))
                    Text("Use headphones while recording to avoid metronome audio bleed.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color(hex: "EF4444").opacity(0.85))
                }
                .padding(.top, -12)
                .transition(.opacity)
            }
            
            if !viewModel.recentFiles.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("RECENT FILES")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                        .padding(.horizontal, 2)
                        .padding(.top, 10)
                    
                    VStack(spacing: 4) {
                        ForEach(viewModel.recentFiles, id: \.self) { url in
                            HStack(spacing: 6) {
                                Button(action: {
                                    withAnimation {
                                        viewModel.analyzeAudio(at: url)
                                    }
                                }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "music.note")
                                            .font(.system(size: 9))
                                            .foregroundColor(Color(hex: "5E6AD2"))
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(url.deletingLastPathComponent().lastPathComponent)
                                            .font(.system(size: 8, design: .monospaced))
                                            .foregroundColor(Color(hex: "374151"))
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Color(hex: "13141C"))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
                                    .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                                
                                Button(action: { viewModel.locateInFinder(url: url) }) {
                                    Image(systemName: "folder")
                                        .font(.system(size: 10))
                                        .foregroundColor(Color(hex: "9CA3AF"))
                                        .frame(width: 24, height: 24)
                                        .background(Color(hex: "13141C"))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                                .help("Show in Finder")

                                Button(action: { viewModel.deleteRecentFile(url: url) }) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundColor(Color(hex: "EF4444"))
                                        .frame(width: 24, height: 24)
                                        .background(Color(hex: "13141C"))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                                .help("Delete file from disk")
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Tap Tempo Button

struct TapTempoButton: View {
    @ObservedObject var viewModel: AudioMemoViewModel
    @State private var flash = false

    var body: some View {
        VStack(spacing: 4) {
            Button(action: {
                viewModel.registerTap()
                flash = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { flash = false }
            }) {
                VStack(spacing: 3) {
                    Text("TAP")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(2)
                    Text("TEMPO")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(2)
                    if viewModel.useManualBPM && viewModel.manualBPM > 0 {
                        Text("\(viewModel.manualBPM) BPM")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(Color(hex: "9B7FE8"))
                    }
                }
                .frame(width: 76, height: 56)
                .background(flash ? Color(hex: "2A2545") : Color(hex: "191A28"))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(flash ? Color(hex: "9B7FE8") : Color(hex: "2D2E45"), lineWidth: 1)
                )
                .cornerRadius(9)
                .foregroundColor(flash ? Color(hex: "9B7FE8") : Color(hex: "9CA3AF"))
                .animation(.easeOut(duration: 0.1), value: flash)
            }
            .buttonStyle(.plain)

            if viewModel.tapTimes.count > 1 {
                Button("Reset") { viewModel.resetTap() }
                    .font(.system(size: 9))
                    .foregroundColor(Color(hex: "4B5563"))
                    .buttonStyle(.plain)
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
        VStack(spacing: 32) {
            ZStack {
                Circle()
                    .fill(Color(hex: "EF4444").opacity(0.1))
                    .frame(width: 110, height: 110)
                    .scaleEffect(pulseScale)
                    .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: pulseScale)
                Circle().fill(Color(hex: "EF4444").opacity(0.2)).frame(width: 84, height: 84)
                Circle().fill(Color(hex: "EF4444")).frame(width: 60, height: 60)
                Image(systemName: "waveform").font(.system(size: 20, weight: .light)).foregroundColor(.white)
            }
            .onAppear { pulseScale = 1.15 }

            VStack(spacing: 6) {
                if viewModel.isOverdubbing {
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: "EF4444")).frame(width: 6, height: 6)
                        Text("Recording Harmony Layer...")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(hex: "EF4444"))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color(hex: "1E1B1B"))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "3D2424"), lineWidth: 1))
                    .cornerRadius(6)
                    .padding(.bottom, 6)
                }

                if viewModel.isCountingIn {
                    VStack(spacing: 8) {
                        Text("Get Ready...")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Color(hex: "9CA3AF"))
                        Text("COUNT-IN: \(viewModel.countInString)")
                            .font(.system(size: 24, weight: .black, design: .monospaced))
                            .foregroundColor(Color(hex: "F59E0B"))
                    }
                } else {
                    Text("Recording...")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                }
                
                if viewModel.isMetronomeDuringRecordingEnabled {
                    let currentBeatOfBar = (viewModel.recordingBeatCount - 1) % 4
                    HStack(spacing: 12) {
                        ForEach(0..<4) { beatIdx in
                            Circle()
                                .fill(currentBeatOfBar == beatIdx
                                      ? (beatIdx == 0 ? Color(hex: "10B981") : Color(hex: "EF4444"))
                                      : Color(hex: "1F2937"))
                                .frame(width: 10, height: 10)
                                .shadow(color: currentBeatOfBar == beatIdx 
                                        ? (beatIdx == 0 ? Color(hex: "10B981").opacity(0.8) : Color(hex: "EF4444").opacity(0.8)) 
                                        : Color.clear, radius: 4)
                                .animation(.spring(response: 0.15, dampingFraction: 0.6), value: currentBeatOfBar)
                        }
                    }
                    .padding(.vertical, 8)
                }

                Text(formattedTime)
                    .font(.system(size: 26, weight: .thin, design: .monospaced))
                    .foregroundColor(Color(hex: "EF4444"))
                    .onReceive(timer) { _ in
                        if !viewModel.isCountingIn {
                            elapsed += 0.1
                        }
                    }
                Text("Hum your melody or tap your rhythm")
                    .font(.system(size: 12)).foregroundColor(Color(hex: "6B7280"))
            }

            Button(action: { viewModel.stopRecording() }) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 9, height: 9)
                    Text("Stop & Convert").font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 26).padding(.vertical, 12)
                .background(Color(hex: "1E1B1B"))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: "EF4444").opacity(0.4), lineWidth: 1))
                .cornerRadius(10).foregroundColor(.white)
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
        VStack(spacing: 24) {
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<12, id: \.self) { i in WaveformBar(index: i) }
            }
            .frame(height: 56)
            VStack(spacing: 10) {
                Text(status)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(Color(hex: "9CA3AF"))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: "1F2937")).frame(height: 3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient(colors: [Color(hex: "5E6AD2"), Color(hex: "9B7FE8")],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * progress, height: 3)
                            .animation(.easeInOut(duration: 0.4), value: progress)
                    }
                }
                .frame(width: 260, height: 3)
            }
        }
    }
}

struct WaveformBar: View {
    let index: Int
    @State private var height: CGFloat = 8
    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(hex: "5E6AD2"), Color(hex: "9B7FE8")],
                                 startPoint: .bottom, endPoint: .top))
            .frame(width: 4, height: height)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.5 + Double(index) * 0.05)
                    .repeatForever(autoreverses: true).delay(Double(index) * 0.07)) {
                    height = CGFloat.random(in: 10...50)
                }
            }
    }
}

// MARK: - Result View (with Piano Roll)

struct ResultView: View {
    @ObservedObject var viewModel: AudioMemoViewModel

    private var resultBinding: Binding<AnalysisResult> {
        Binding(
            get: { self.viewModel.activeResult ?? AnalysisResult(bpm: 120, key: "C", mode: "major", timeSignature: "4/4", outputPath: "", pitchMethod: "", layers: [], ticksPerBeat: 480) },
            set: { self.viewModel.activeResult = $0 }
        )
    }

    var body: some View {
        let result = resultBinding.wrappedValue
        VStack(spacing: 16) {
            // Top bar: stats + actions
            HStack(alignment: .center, spacing: 12) {
                // BPM (editable) + Metronome Toggle
                HStack(spacing: 4) {
                    BPMEditor(bpm: resultBinding.bpm)
                    
                    Button(action: {
                        viewModel.isClickTrackEnabled.toggle()
                    }) {
                        Image(systemName: viewModel.isClickTrackEnabled ? "metronome.fill" : "metronome")
                            .font(.system(size: 11))
                            .foregroundColor(viewModel.isClickTrackEnabled ? Color(hex: "5E6AD2") : Color(hex: "6B7280"))
                            .frame(width: 24, height: 32)
                            .background(Color(hex: "13141C"))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(viewModel.isClickTrackEnabled ? Color(hex: "5E6AD2") : Color(hex: "1F2130"), lineWidth: 1))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Metronome Click Track")
                }

                // Key & Mode (editable) + Preview Scale Button
                HStack(spacing: 4) {
                    KeyEditor(key: resultBinding.key, mode: resultBinding.mode)
                    
                    Button(action: {
                        viewModel.previewScale(key: result.key, mode: result.mode)
                    }) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: "9B7FE8"))
                            .frame(width: 24, height: 32)
                            .background(Color(hex: "13141C"))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help("Preview Scale")
                }

                // Time Signature (editable)
                TimeSignatureEditor(timeSignature: resultBinding.timeSignature)

                // Quantize dropdown Menu
                QuantizeEditor(quantizeGrid: $viewModel.quantizeGrid)

                // Diatonic Snap toggle
                VStack(alignment: .leading, spacing: 4) {
                    Text("DIATONIC SNAP")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                    Toggle("", isOn: $viewModel.restrictToScale)
                        .toggleStyle(.switch)
                        .scaleEffect(0.7)
                        .frame(width: 50, height: 24)
                }

                Spacer()
                
                if viewModel.isCountingIn {
                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "F59E0B"))
                        Text("COUNT-IN:")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(hex: "F59E0B"))
                        Text(viewModel.countInString)
                            .font(.system(size: 14, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color(hex: "261C0D"))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: "F59E0B").opacity(0.4), lineWidth: 1))
                    .cornerRadius(10)
                } else if case .recording = viewModel.state {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: "EF4444")).frame(width: 8, height: 8)
                        Text("RECORDING HARMONY...")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(hex: "EF4444"))
                        
                        if viewModel.isMetronomeDuringRecordingEnabled {
                            let currentBeatOfBar = (viewModel.recordingBeatCount - 1) % 4
                            HStack(spacing: 6) {
                                ForEach(0..<4) { beatIdx in
                                    Circle()
                                        .fill(currentBeatOfBar == beatIdx
                                              ? (beatIdx == 0 ? Color(hex: "10B981") : Color(hex: "EF4444"))
                                              : Color(hex: "1F2937"))
                                        .frame(width: 8, height: 8)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color(hex: "260D0D"))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: "EF4444").opacity(0.4), lineWidth: 1))
                    .cornerRadius(10)
                }
                
                Spacer()

                // Playback & Layering
                HStack(spacing: 8) {
                    PlaybackControls(viewModel: viewModel, result: result)
                    
                    // Eraser Tool
                    Button(action: {
                        viewModel.isEraserMode.toggle()
                    }) {
                        Image(systemName: viewModel.isEraserMode ? "eraser.line.dashed.fill" : "eraser.line.dashed")
                            .font(.system(size: 13))
                            .frame(width: 32, height: 32)
                            .background(viewModel.isEraserMode ? Color(hex: "3D2424") : Color(hex: "13141C"))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(viewModel.isEraserMode ? Color(hex: "EF4444") : Color(hex: "1F2130"), lineWidth: 1))
                            .cornerRadius(6)
                            .foregroundColor(viewModel.isEraserMode ? Color(hex: "EF4444") : Color(hex: "9CA3AF"))
                    }
                    .buttonStyle(.plain)
                    .help("Eraser Tool: Click notes on the piano roll to delete them")

                    if case .recording = viewModel.state {
                        Button(action: {
                            viewModel.stopRecording()
                        }) {
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 1).fill(.white).frame(width: 6, height: 6)
                                Text("Stop Rec")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Color(hex: "3D1B1B"))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "EF4444"), lineWidth: 1))
                            .cornerRadius(8)
                            .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                        .help("Stop recording and compile the track")
                    } else {
                        Button(action: {
                            viewModel.startOverdub(with: result)
                        }) {
                            HStack(spacing: 4) {
                                Circle().fill(Color(hex: "EF4444")).frame(width: 6, height: 6)
                                Text("Add Layer")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Color(hex: "1F1A1A"))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "4D2424"), lineWidth: 1))
                            .cornerRadius(8)
                            .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                        .help("Record a harmony layer on top of this MIDI")
                    }
                }

                Divider().frame(height: 36).background(Color(hex: "2D2E45"))

                // Export
                Button(action: { viewModel.saveMIDI(from: result) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 12))
                        Text("Save MIDI").font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(LinearGradient(colors: [Color(hex: "5E6AD2"), Color(hex: "4A56BF")],
                                               startPoint: .top, endPoint: .bottom))
                    .cornerRadius(8).foregroundColor(.white)
                }
                .buttonStyle(.plain)

                Button(action: { viewModel.reset() }) {
                    Text("New")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Color(hex: "1A1B23"))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "2D2E45"), lineWidth: 1))
                        .cornerRadius(8).foregroundColor(Color(hex: "9CA3AF"))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 16) {
                // Sidebar: Track Layers Manager & Region Editor
                VStack(alignment: .leading, spacing: 16) {
                    Text("TRACK LAYERS")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(Color(hex: "6B7280"))
                        .padding(.horizontal, 4)
                    
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(0..<result.layers.count, id: \.self) { idx in
                                LayerCard(idx: idx, result: resultBinding, viewModel: viewModel)
                            }
                        }
                    }
                    
                    Spacer()
                    
                    Divider().background(Color(hex: "2D2E45"))
                    
                    RegionEditorCard(result: resultBinding, viewModel: viewModel)
                }
                .frame(width: 200)
                .padding(.vertical, 8)
                
                // Piano Roll
                PianoRollView(result: result, viewModel: viewModel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: "0E0F16"))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
            }
        }
        .onChange(of: result.bpm) { _ in
            if var r = viewModel.activeResult {
                viewModel.updateNotesTicks(for: &r)
                viewModel.activeResult = r
            }
        }
        .onChange(of: result.key) { _ in
            if var r = viewModel.activeResult {
                viewModel.updateNotesTicks(for: &r)
                viewModel.activeResult = r
            }
        }
        .onChange(of: result.mode) { _ in
            if var r = viewModel.activeResult {
                viewModel.updateNotesTicks(for: &r)
                viewModel.activeResult = r
            }
        }
        .onChange(of: viewModel.quantizeGrid) { _ in
            if var r = viewModel.activeResult {
                viewModel.updateNotesTicks(for: &r)
                viewModel.activeResult = r
            }
        }
        .onChange(of: viewModel.restrictToScale) { _ in
            if var r = viewModel.activeResult {
                viewModel.updateNotesTicks(for: &r)
                viewModel.activeResult = r
            }
        }
    }
}

// MARK: - BPM Editor (inline editable in result)

struct BPMEditor: View {
    @Binding var bpm: Double
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 4) {
            Text("BPM").font(.system(size: 9, weight: .medium)).tracking(2).foregroundColor(Color(hex: "6B7280"))
            HStack(spacing: 4) {
                Button(action: { bpm = max(40, (bpm - 1).rounded()) }) {
                    Image(systemName: "minus").font(.system(size: 9))
                        .frame(width: 18, height: 18).background(Color(hex: "1F2130")).cornerRadius(4).foregroundColor(Color(hex: "9CA3AF"))
                }
                .buttonStyle(.plain)

                Text("\(Int(bpm.rounded()))")
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .frame(minWidth: 44)

                Button(action: { bpm = min(240, (bpm + 1).rounded()) }) {
                    Image(systemName: "plus").font(.system(size: 9))
                        .frame(width: 18, height: 18).background(Color(hex: "1F2130")).cornerRadius(4).foregroundColor(Color(hex: "9CA3AF"))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color(hex: "13141C"))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
        .cornerRadius(10)
    }
}

// MARK: - Key & Time Signature Editors

struct KeyEditor: View {
    @Binding var key: String
    @Binding var mode: String

    let keys = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    let modes = ["major", "minor"]

    func getRelativeKey(for key: String, mode: String) -> (key: String, mode: String) {
        let keys = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        guard let idx = keys.firstIndex(of: key) else { return ("C", "major") }
        if mode.lowercased() == "major" {
            let relIdx = (idx - 3 + 12) % 12
            return (keys[relIdx], "minor")
        } else {
            let relIdx = (idx + 3) % 12
            return (keys[relIdx], "major")
        }
    }

    var body: some View {
        Menu {
            let relative = getRelativeKey(for: key, mode: mode)
            Section("Relative Scale") {
                Button("Switch to Relative (\(relative.key) \(relative.mode == "minor" ? "minor" : "major"))") {
                    key = relative.key
                    mode = relative.mode
                }
            }
            Section("Key") {
                ForEach(keys, id: \.self) { k in
                    Button(k) { key = k }
                }
            }
            Section("Mode") {
                ForEach(modes, id: \.self) { m in
                    Button(m.capitalized) { mode = m }
                }
            }
        } label: {
            VStack(spacing: 2) {
                Text("KEY").font(.system(size: 8, weight: .medium)).tracking(1.5).foregroundColor(Color(hex: "6B7280"))
                HStack(spacing: 2) {
                    Image(systemName: "music.note").font(.system(size: 9, weight: .light)).foregroundColor(Color(hex: "5E6AD2"))
                    Text("\(key) \(mode == "minor" ? "min" : "maj")")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
                let relative = getRelativeKey(for: key, mode: mode)
                Text("Rel: \(relative.key) \(relative.mode == "minor" ? "min" : "maj")")
                    .font(.system(size: 7, weight: .medium, design: .monospaced))
                    .foregroundColor(Color(hex: "9B7FE8"))
            }
            .frame(minWidth: 80)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color(hex: "13141C"))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

struct TimeSignatureEditor: View {
    @Binding var timeSignature: String

    let signatures = ["4/4", "3/4", "6/8", "2/4", "5/4"]

    var body: some View {
        Menu {
            ForEach(signatures, id: \.self) { sig in
                Button(sig) { timeSignature = sig }
            }
        } label: {
            VStack(spacing: 4) {
                Text("TIME").font(.system(size: 8, weight: .medium)).tracking(1.5).foregroundColor(Color(hex: "6B7280"))
                HStack(spacing: 2) {
                    Image(systemName: "timer").font(.system(size: 9, weight: .light)).foregroundColor(Color(hex: "5E6AD2"))
                    Text(timeSignature)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
            }
            .frame(minWidth: 60)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color(hex: "13141C"))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Quantize Editor

struct QuantizeEditor: View {
    @Binding var quantizeGrid: QuantizeGrid

    var body: some View {
        Menu {
            ForEach(QuantizeGrid.allCases, id: \.self) { grid in
                Button(grid.rawValue) { quantizeGrid = grid }
            }
        } label: {
            VStack(spacing: 4) {
                Text("QUANTIZE").font(.system(size: 8, weight: .medium)).tracking(1.5).foregroundColor(Color(hex: "6B7280"))
                HStack(spacing: 2) {
                    Image(systemName: "grid").font(.system(size: 9, weight: .light)).foregroundColor(Color(hex: "5E6AD2"))
                    Text(quantizeGrid.rawValue)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
            }
            .frame(minWidth: 70)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color(hex: "13141C"))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Stat Card

struct StatCard: View {
    let label: String
    let value: String
    let icon: String
    var body: some View {
        VStack(spacing: 4) {
            Text(label).font(.system(size: 9, weight: .medium)).tracking(2).foregroundColor(Color(hex: "6B7280"))
            Image(systemName: icon).font(.system(size: 12, weight: .light)).foregroundColor(Color(hex: "5E6AD2"))
            Text(value).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundColor(.white)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Color(hex: "13141C"))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: "1F2130"), lineWidth: 1))
        .cornerRadius(10)
    }
}

// MARK: - Playback Controls

struct PlaybackControls: View {
    @ObservedObject var viewModel: AudioMemoViewModel
    let result: AnalysisResult

    var body: some View {
        HStack(spacing: 10) {
            // Rewind
            Button(action: { viewModel.stopPlayback() }) {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 12))
                    .frame(width: 30, height: 30)
                    .background(Color(hex: "1A1B23"))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: "2D2E45"), lineWidth: 1))
                    .cornerRadius(7).foregroundColor(Color(hex: "9CA3AF"))
            }
            .buttonStyle(.plain)

            // Play/Pause
            Button(action: {
                if viewModel.isPlaying {
                    viewModel.pausePlayback()
                } else {
                    viewModel.startPlayback(result: result)
                }
            }) {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13))
                    .frame(width: 36, height: 36)
                    .background(LinearGradient(colors: [Color(hex: "5E6AD2"), Color(hex: "4A56BF")],
                                               startPoint: .top, endPoint: .bottom))
                    .cornerRadius(9).foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Piano Roll View

struct PianoRollView: View {
    let result: AnalysisResult
    @ObservedObject var viewModel: AudioMemoViewModel

    @State private var hoveredNote: MIDINote? = nil

    private let keyWidth: CGFloat = 36
    private let noteHeight: CGFloat = 10
    private let headerHeight: CGFloat = 24

    // Visible pitch range
    private var minPitch: Int { max(0,  (result.notes.map { $0.pitch }.min() ?? 48) - 4) }
    private var maxPitch: Int { min(127, (result.notes.map { $0.pitch }.max() ?? 72) + 4) }
    private var pitchRange: Int { maxPitch - minPitch + 1 }
    private var totalTicks: Int { (result.notes.map { $0.endTick }.max() ?? result.ticksPerBeat * 4) + result.ticksPerBeat }

    private func layerColor(idx: Int) -> Color {
        let colors = [
            Color(hex: "5E6AD2"), // Primary (Melody/Layer 1) - Purple/Blue
            Color(hex: "4CAF7D"), // Layer 2 - Green
            Color(hex: "F59E0B"), // Layer 3 - Orange
            Color(hex: "9B7FE8"), // Layer 4 - Light Purple
            Color(hex: "2DD4BF")  // Layer 5 - Teal
        ]
        return colors[idx % colors.count]
    }

    private func isBlackKey(_ pitch: Int) -> Bool {
        [1,3,6,8,10].contains(pitch % 12)
    }

    private func noteName(_ pitch: Int) -> String {
        let names = ["C","C#","D","D#","E","F","F#","G","G#","A","A#","B"]
        return "\(names[pitch % 12])\(pitch / 12 - 1)"
    }

    var body: some View {
        GeometryReader { geo in
            let rollWidth = geo.size.width - keyWidth
            let tickScale = rollWidth / CGFloat(totalTicks)
            let totalHeight = CGFloat(pitchRange) * noteHeight + headerHeight

            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                ZStack(alignment: .topLeading) {
                    // ── Background rows ──────────────────────────────────
                    VStack(spacing: 0) {
                        Color.clear.frame(height: headerHeight)
                        ForEach((minPitch...maxPitch).reversed(), id: \.self) { pitch in
                            Rectangle()
                                .fill(isBlackKey(pitch)
                                      ? Color(hex: "0B0C12")
                                      : Color(hex: "0F1018"))
                                .frame(height: noteHeight)
                                .overlay(Rectangle()
                                    .fill(Color(hex: "1A1B26").opacity(0.5))
                                    .frame(height: 0.5), alignment: .bottom)
                        }
                    }
                    .frame(width: rollWidth + keyWidth)

                    // ── Beat grid lines ──────────────────────────────────
                    ForEach(0..<(totalTicks / result.ticksPerBeat + 1), id: \.self) { beat in
                        let x = keyWidth + CGFloat(beat * result.ticksPerBeat) * tickScale
                        Rectangle()
                            .fill(beat % 4 == 0 ? Color(hex: "2A2B3A") : Color(hex: "1A1B26"))
                            .frame(width: beat % 4 == 0 ? 1 : 0.5, height: totalHeight)
                            .offset(x: x)
                    }

                    // ── Beat numbers header ──────────────────────────────
                    ForEach(0..<(totalTicks / result.ticksPerBeat + 1), id: \.self) { beat in
                        let x = keyWidth + CGFloat(beat * result.ticksPerBeat) * tickScale
                        if beat % 2 == 0 {
                            Text("\(beat + 1)")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(Color(hex: "4B5563"))
                                .offset(x: x + 3, y: 5)
                        }
                    }

                    // ── C marker lines ───────────────────────────────────
                    ForEach((minPitch...maxPitch).reversed(), id: \.self) { pitch in
                        if pitch % 12 == 0 {
                            let row = maxPitch - pitch
                            Rectangle()
                                .fill(Color(hex: "2A2B3A"))
                                .frame(width: rollWidth + keyWidth, height: 0.5)
                                .offset(y: headerHeight + CGFloat(row) * noteHeight)
                        }
                    }

                    // ── MIDI Notes ───────────────────────────────────────
                    ForEach(Array(result.layers.enumerated()), id: \.element.id) { layerOffset, layer in
                        if layer.isActive {
                            ForEach(layer.notes) { note in
                                NoteBlockView(
                                    note: note,
                                    layerOffset: layerOffset,
                                    transposeOctaves: layer.transposeOctaves,
                                    maxPitch: maxPitch,
                                    keyWidth: keyWidth,
                                    tickScale: tickScale,
                                    noteHeight: noteHeight,
                                    headerHeight: headerHeight,
                                    layerColor: layerColor(idx: layerOffset),
                                    viewModel: viewModel,
                                    hoveredNote: $hoveredNote
                                )
                            }
                        }
                    }

                    // ── Playback cursor ──────────────────────────────────
                    if viewModel.isPlaying || viewModel.playbackTick > 0 {
                        let cursorX = keyWidth + CGFloat(viewModel.playbackTick) * tickScale
                        Rectangle()
                            .fill(Color.white.opacity(0.8))
                            .frame(width: 1.5, height: totalHeight)
                            .offset(x: cursorX)
                    }

                    // ── Piano keyboard (left column) ─────────────────────
                    VStack(spacing: 0) {
                        Color.clear.frame(height: headerHeight)
                        ForEach((minPitch...maxPitch).reversed(), id: \.self) { pitch in
                            ZStack(alignment: .trailing) {
                                Rectangle()
                                    .fill(isBlackKey(pitch) ? Color(hex: "1A1A1A") : Color(hex: "2A2B38"))
                                    .frame(width: keyWidth, height: noteHeight)
                                    .overlay(Rectangle().fill(Color(hex: "111218")).frame(height: 0.5), alignment: .bottom)
                                if pitch % 12 == 0 {
                                    Text(noteName(pitch))
                                        .font(.system(size: 7, design: .monospaced))
                                        .foregroundColor(Color(hex: "6B7280"))
                                        .padding(.trailing, 3)
                                }
                            }
                        }
                    }
                }
                .frame(width: max(rollWidth + keyWidth, keyWidth + CGFloat(totalTicks) * tickScale),
                       height: totalHeight)
            }
            .overlay(
                Group {
                    if let note = hoveredNote {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 3) {
                                Image(systemName: "info.circle.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor(Color(hex: "9B7FE8"))
                                Text("\(noteName(note.pitch)) (\(note.pitch))")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                            }
                            Divider().background(Color(hex: "2D2E45"))
                            Text("Start: \(String(format: "%.2fs", note.startSec))")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(Color(hex: "9CA3AF"))
                            Text("Length: \(String(format: "%.2fs", note.endSec - note.startSec))")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(Color(hex: "9CA3AF"))
                            Text("Velocity: \(note.velocity)")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(Color(hex: "9CA3AF"))
                        }
                        .padding(8)
                        .frame(width: 110)
                        .background(Color(hex: "13141C").opacity(0.85))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "2D2E45"), lineWidth: 1))
                        .cornerRadius(6)
                        .padding(10)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .animation(.easeOut(duration: 0.15), value: hoveredNote?.id),
                alignment: .topTrailing
            )
        }
    }
}

// MARK: - Layer Card

struct LayerCard: View {
    let idx: Int
    @Binding var result: AnalysisResult
    @ObservedObject var viewModel: AudioMemoViewModel
    
    var body: some View {
        if idx < result.layers.count {
            let layer = result.layers[idx]
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    // Power Button (Track Enable/Disable)
                    Button(action: {
                        result.layers[idx].isActive.toggle()
                        viewModel.updateNotesTicks(for: &result)
                    }) {
                        Image(systemName: layer.isActive ? "power" : "power.circle")
                            .font(.system(size: 10))
                            .foregroundColor(layer.isActive ? Color(hex: "10B981") : Color(hex: "6B7280"))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(layer.isActive ? "Disable Track" : "Enable Track")
                    
                    // Track Name TextField (Inline Renaming)
                    TextField("Track Name", text: $result.layers[idx].name)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(layer.isActive ? .white : Color(hex: "6B7280"))
                        .textFieldStyle(.plain)
                        .frame(maxWidth: 80)
                    
                    Spacer()
                    
                    // Mute Audio (Original Audio Player)
                    Button(action: {
                        viewModel.toggleAudioMute(layerId: layer.id)
                    }) {
                        Image(systemName: layer.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 9))
                            .foregroundColor(layer.isAudioMuted ? Color(hex: "6B7280") : Color(hex: "10B981"))
                            .frame(width: 20, height: 20)
                            .background(Color(hex: "1A1B23"))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help("Mute/Unmute original audio")

                    // Mute MIDI (Mute synthesized piano roll)
                    Button(action: {
                        viewModel.toggleMidiMute(layerId: layer.id)
                    }) {
                        Image(systemName: layer.isMidiMuted ? "music.note.slash" : "music.note")
                            .font(.system(size: 9))
                            .foregroundColor(layer.isMidiMuted ? Color(hex: "6B7280") : Color(hex: "5E6AD2"))
                            .frame(width: 20, height: 20)
                            .background(Color(hex: "1A1B23"))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help("Mute/Unmute MIDI notes")
                    
                    // Track Delete Button
                    if result.layers.count > 1 {
                        Button(action: {
                            result.layers.remove(at: idx)
                            viewModel.updateNotesTicks(for: &result)
                        }) {
                            Image(systemName: "trash")
                                .font(.system(size: 9))
                                .foregroundColor(Color(hex: "EF4444"))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                    }
                }
                
                // Octave selector
                HStack(spacing: 4) {
                    Text("OCTAVE:")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundColor(Color(hex: "6B7280"))
                    
                    Picker("", selection: Binding(
                        get: { layer.transposeOctaves },
                        set: { val in
                            result.layers[idx].transposeOctaves = val
                            viewModel.updateNotesTicks(for: &result)
                        }
                    )) {
                        Text("-2").tag(-2)
                        Text("-1").tag(-1)
                        Text("0").tag(0)
                        Text("+1").tag(1)
                        Text("+2").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .scaleEffect(0.75)
                    .frame(width: 100)
                }
            }
            .padding(8)
            .background(Color(hex: "13141C"))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(layer.isActive ? Color(hex: "2D2E45") : Color.clear, lineWidth: 1))
        }
    }
}

// MARK: - Region Editor Card

struct RegionEditorCard: View {
    @Binding var result: AnalysisResult
    @ObservedObject var viewModel: AudioMemoViewModel
    
    @State private var startBeat: Double = 1.0
    @State private var endBeat: Double = 5.0
    @State private var selectedLayerIdx = -1
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DELETE REGION")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(1.5)
                .foregroundColor(Color(hex: "6B7280"))
            
            VStack(spacing: 6) {
                HStack {
                    Text("From Beat:")
                        .font(.system(size: 9))
                        .foregroundColor(Color(hex: "9CA3AF"))
                    Spacer()
                    TextField("", value: $startBeat, format: .number)
                        .textFieldStyle(.plain)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.white)
                        .frame(width: 32)
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color(hex: "1A1B23"))
                        .cornerRadius(4)
                }
                
                HStack {
                    Text("To Beat:")
                        .font(.system(size: 9))
                        .foregroundColor(Color(hex: "9CA3AF"))
                    Spacer()
                    TextField("", value: $endBeat, format: .number)
                        .textFieldStyle(.plain)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.white)
                        .frame(width: 32)
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color(hex: "1A1B23"))
                        .cornerRadius(4)
                }
                
                HStack {
                    Text("Track:")
                        .font(.system(size: 9))
                        .foregroundColor(Color(hex: "9CA3AF"))
                    Spacer()
                    Picker("", selection: $selectedLayerIdx) {
                        Text("All").tag(-1)
                        ForEach(0..<result.layers.count, id: \.self) { i in
                            Text(result.layers[i].name).tag(i)
                        }
                    }
                    .scaleEffect(0.75)
                    .frame(width: 65)
                }
            }
            
            Button(action: {
                let startTick = Int((startBeat - 1) * Double(result.ticksPerBeat))
                let endTick = Int((endBeat - 1) * Double(result.ticksPerBeat))
                
                for i in 0..<result.layers.count {
                    if selectedLayerIdx == -1 || selectedLayerIdx == i {
                        result.layers[i].notes.removeAll { note in
                            note.startTick >= startTick && note.startTick < endTick
                        }
                    }
                }
                viewModel.updateNotesTicks(for: &result)
            }) {
                HStack {
                    Spacer()
                    Image(systemName: "eraser.fill").font(.system(size: 9))
                    Text("Clear Region").font(.system(size: 9, weight: .bold))
                    Spacer()
                }
                .padding(.vertical, 6)
                .background(Color(hex: "3D2424"))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "EF4444").opacity(0.4), lineWidth: 1))
                .cornerRadius(6)
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(Color(hex: "13141C"))
        .cornerRadius(8)
    }
}

// MARK: - Note Block View

struct NoteBlockView: View {
    let note: MIDINote
    let layerOffset: Int
    let transposeOctaves: Int
    let maxPitch: Int
    let keyWidth: CGFloat
    let tickScale: CGFloat
    let noteHeight: CGFloat
    let headerHeight: CGFloat
    let layerColor: Color
    
    @ObservedObject var viewModel: AudioMemoViewModel
    @Binding var hoveredNote: MIDINote?
    
    @State private var isHovered = false
    
    var transposedPitch: Int {
        max(0, min(127, note.pitch + transposeOctaves * 12))
    }
    var row: Int {
        maxPitch - transposedPitch
    }
    var x: CGFloat {
        keyWidth + CGFloat(note.startTick) * tickScale
    }
    var w: CGFloat {
        max(CGFloat(note.endTick - note.startTick) * tickScale - 1, 3)
    }
    var y: CGFloat {
        headerHeight + CGFloat(row) * noteHeight
    }
    
    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(viewModel.isEraserMode && isHovered ? Color(hex: "EF4444") : layerColor)
            .opacity(0.85)
            .frame(width: w, height: noteHeight - 1.5)
            .offset(x: x, y: y + 0.75)
            .onTapGesture {
                if viewModel.isEraserMode {
                    viewModel.deleteNote(noteId: note.id)
                } else {
                    viewModel.playSingleNote(pitch: transposedPitch)
                }
            }
            .onHover { hovering in
                isHovered = hovering
                withAnimation(.easeOut(duration: 0.12)) {
                    if hovering {
                        hoveredNote = MIDINote(
                            pitch: transposedPitch,
                            originalPitch: note.originalPitch,
                            startTick: note.startTick,
                            endTick: note.endTick,
                            velocity: note.velocity,
                            startSec: note.startSec,
                            endSec: note.endSec
                        )
                    } else {
                        hoveredNote = nil
                    }
                }
            }
    }
}

// MARK: - Error View

struct ErrorView: View {
    let message: String
    let onRetry: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 32, weight: .ultraLight)).foregroundColor(Color(hex: "F59E0B"))
            VStack(spacing: 7) {
                Text("Analysis Failed").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                Text(message)
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(Color(hex: "6B7280"))
                    .multilineTextAlignment(.center).frame(maxWidth: 380)
            }
            Button(action: onRetry) {
                Text("Try Again").font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 26).padding(.vertical, 10)
                    .background(Color(hex: "1A1B23"))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: "2D2E45"), lineWidth: 1))
                    .cornerRadius(9).foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Footer

struct FooterView: View {
    var body: some View {
        Text("Powered by Basic Pitch · librosa · music21 · mido")
            .font(.system(size: 9)).tracking(0.5).foregroundColor(Color(hex: "374151"))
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
        default:(a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
}

#Preview { ContentView() }
