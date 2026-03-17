// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

struct MainWindowStatusBar: View {
    let appState: AppState
    let pipeline: PipelineManager

    var body: some View {
        HStack {
            Label(
                String(format: "%.1f FPS", appState.currentFPS),
                systemImage: "speedometer"
            )

            Spacer()

            if let cameraError = pipeline.cameraManager.lastError {
                Label(cameraError, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if appState.isFaceDetected {
                Label("Face Detected", systemImage: "face.smiling")
                    .foregroundStyle(.green)
            } else {
                Label("No Face", systemImage: "face.dashed")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            let handCount = (appState.latestBlendshapes.leftHand.isDetected ? 1 : 0)
                + (appState.latestBlendshapes.rightHand.isDetected ? 1 : 0)
            Label("Hands: \(handCount)", systemImage: "hand.raised")
                .foregroundStyle(handCount > 0 ? .green : .secondary)

            if !appState.latestBlendshapes.gestures.isEmpty {
                let activeGestures = appState.latestBlendshapes.gestures
                    .map(\.rawValue)
                    .sorted()
                    .joined(separator: ", ")
                Label(activeGestures, systemImage: "sparkles")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Label(
                "\(appState.totalFrames) frames",
                systemImage: "film"
            )

            Spacer()

            Label(
                appState.useRealCameraPassthrough ? "Output: Virtual Avatar (Preview: Camera)" : "Output: Virtual Avatar",
                systemImage: appState.useRealCameraPassthrough ? "camera.fill" : "sparkles.tv"
            )
            .foregroundStyle(.secondary)

            Spacer()

            if pipeline.extensionBridge.hasConnectedClient {
                Label("Client Connected", systemImage: "video.fill")
                    .foregroundStyle(.green)
            } else {
                Label("No Client", systemImage: "video.slash")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}
