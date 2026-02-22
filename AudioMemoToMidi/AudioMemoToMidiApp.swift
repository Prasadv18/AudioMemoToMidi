//
//  AudioMemoToMidiApp.swift
//  AudioMemoToMidi
//
//  Created by Prasad Vidhyabaskaran on 2/22/26.
//
import SwiftUI

@main
struct AudioMemoToMIDIApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
