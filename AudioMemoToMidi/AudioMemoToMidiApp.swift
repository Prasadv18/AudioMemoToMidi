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
            CommandGroup(replacing: .newItem) {
                Button("Open File...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenFilePicker"), object: nil)
                }
                .keyboardShortcut("O", modifiers: .command)
                
                RecentFilesMenu()
            }
        }
    }
}

struct RecentFilesMenu: View {
    @State private var recentPaths: [String] = []
    
    var body: some View {
        Menu("Open Recent") {
            if recentPaths.isEmpty {
                Button("No Recent Items") { }
                    .disabled(true)
            } else {
                ForEach(recentPaths, id: \.self) { path in
                    let url = URL(fileURLWithPath: path)
                    Button(url.lastPathComponent) {
                        NotificationCenter.default.post(name: NSNotification.Name("AnalyzeFile"), object: path)
                    }
                }
            }
        }
        .onAppear {
            recentPaths = UserDefaults.standard.stringArray(forKey: "recentFiles") ?? []
        }
    }
}

