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

struct AnalysisResult: Identifiable {
    let id = UUID()
    var bpm: Double
    var key: String
    var mode: String
    var timeSignature: String
    let outputPath: String
    let pitchMethod: String
    var notes: [MIDINote]
    let ticksPerBeat: Int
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
