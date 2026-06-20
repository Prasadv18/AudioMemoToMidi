//
//  Models.swift
//  AudioMemoToMidi
//
//  Created by Prasad Vidhyabaskaran on 2/22/26.
//

import Foundation

// MARK: - Shared Models (used by both ContentView and ViewModel)

struct MIDINote: Identifiable {
    let id = UUID()
    var pitch: Int
    let originalPitch: Int
    let startTick: Int
    let endTick: Int
    let velocity: Int
    let startSec: Double
    let endSec: Double
}

struct AudioLayer: Identifiable {
    let id = UUID()
    var name: String
    var notes: [MIDINote]
    var transposeOctaves: Int = 0 // -2 to +2 octaves
    var isActive: Bool = true
    var audioURL: URL? = nil
    var isAudioMuted: Bool = false
    var isMidiMuted: Bool = false
}

struct AnalysisResult: Identifiable {
    let id = UUID()
    var bpm: Double
    var key: String
    var mode: String
    var timeSignature: String
    let outputPath: String
    let pitchMethod: String
    var layers: [AudioLayer]
    let ticksPerBeat: Int

    var notes: [MIDINote] {
        layers.filter { $0.isActive && !$0.isMidiMuted }.flatMap { layer in
            layer.notes.map { note in
                var transNote = note
                transNote.pitch = max(0, min(127, note.pitch + layer.transposeOctaves * 12))
                return transNote
            }
        }
    }
}

enum AppState {
    case idle
    case recording
    case analyzing
    case done(AnalysisResult)
    case error(String)
}

enum QuantizeGrid: String, CaseIterable {
    case quarter       = "1/4"
    case eighth        = "1/8"
    case sixteenth     = "1/16"
    case thirtysecond  = "1/32"

    var divisor: Int {
        switch self {
        case .quarter:      return 1
        case .eighth:       return 2
        case .sixteenth:    return 4
        case .thirtysecond: return 8
        }
    }
}
