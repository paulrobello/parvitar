// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// Camera tuning controls for the VRM renderer.
struct VRMCameraTuningContent: View {
    @Environment(AppState.self) var appState
    @Environment(PipelineManager.self) var pipeline
    @Binding var isVRMCameraExpanded: Bool

    var body: some View {
        @Bindable var state = appState
        CollapsibleGroupBox("Camera Tuning", isExpanded: $isVRMCameraExpanded) {
            TuningSlider(
                label: "Zoom",
                value: $state.cameraZoom,
                range: 0.3 ... 3.0,
                step: 0.05,
                format: "%.2f"
            )
            .onChange(of: appState.cameraZoom) { _, newValue in
                pipeline.setCameraZoom(Float(newValue))
            }

            TuningSlider(
                label: "Orbit",
                value: $state.cameraOrbit,
                range: -180 ... 180,
                step: 1,
                format: "%.0f°"
            )
            .onChange(of: appState.cameraOrbit) { _, newValue in
                pipeline.setCameraOrbit(Float(newValue * .pi / 180.0))
            }

            TuningSlider(
                label: "Height",
                value: $state.cameraHeightOffset,
                range: -0.5 ... 0.5,
                step: 0.01,
                format: "%.2f"
            )
            .onChange(of: appState.cameraHeightOffset) { _, newValue in
                pipeline.setCameraHeightOffset(Float(newValue))
            }

            Button("Reset Camera") {
                appState.resetCamera()
                pipeline.resetCamera()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
