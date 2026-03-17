// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// Main entry point for the Parvitar application.
@main
struct ParvitarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var appState = AppState()
    @State private var pipeline = PipelineManager()

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environment(appState)
                .environment(pipeline)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 800, height: 720)

        MenuBarExtra("Parvitar", systemImage: "person.crop.circle") {
            StatusBarMenu()
                .environment(appState)
                .environment(pipeline)
        }
    }
}
