// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// Menu bar extra controls for quick access to Parvitar functions.
struct StatusBarMenu: View {
    @Environment(AppState.self) private var appState
    @Environment(PipelineManager.self) private var pipeline

    var body: some View {
        VStack {
            Button(pipeline.isRunning ? "Stop Pipeline" : "Start Pipeline") {
                if pipeline.isRunning {
                    pipeline.stop()
                    appState.isPipelineRunning = false
                } else {
                    pipeline.start(appState: appState)
                    appState.isPipelineRunning = true
                }
            }
            .keyboardShortcut("p", modifiers: [.command])

            Divider()

            HStack {
                Text("FPS:")
                Text(String(format: "%.1f", appState.currentFPS))
            }

            HStack {
                Text("Face:")
                Text(appState.isFaceDetected ? "Detected" : "None")
            }

            Divider()

            @Bindable var state = appState
            Toggle("Mock Tracker", isOn: $state.useMockTracker)
            Toggle("Mock Renderer", isOn: $state.useMockRenderer)
            Toggle("Debug Overlay", isOn: $state.showBlendshapeDebug)
            Toggle("Hand Overlay", isOn: $state.showHandTrackingOverlay)

            Divider()

            Button("Show Window") {
                NSApp.activate(ignoringOtherApps: true)
                if let window = NSApp.windows.first(where: { $0.title == "Parvitar" }) {
                    window.makeKeyAndOrderFront(nil)
                }
            }

            Button("Quit Parvitar") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: [.command])
        }
    }
}
