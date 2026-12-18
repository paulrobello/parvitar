// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

struct TrackingTuningContent: View {
    let appState: AppState
    let pipeline: PipelineManager
    @Binding var isTrackingTuningExpanded: Bool

    var body: some View {
        @Bindable var state = appState
        // Tuning sliders are rendered outside the List to avoid
        // re-render-during-drag issues with @Observable bindings.
        CollapsibleGroupBox("Tracking Tuning", isExpanded: $isTrackingTuningExpanded) {
            if appState.rendererType == .vrm {
                TuningSlider(
                    label: "Head Sensitivity",
                    value: $state.headSensitivity,
                    range: 0.5 ... 5.0,
                    step: 0.1,
                    format: "%.1f"
                )
                .onChange(of: appState.headSensitivity) { _, newValue in
                    pipeline.setHeadSensitivity(newValue)
                }
            }

            TuningSlider(
                label: "Expression Sensitivity",
                value: $state.expressionSensitivity,
                range: 0.5 ... 3.0,
                step: 0.1,
                format: "%.1f"
            )
            .onChange(of: appState.expressionSensitivity) { _, newValue in
                pipeline.setExpressionSensitivity(newValue)
            }

            TuningSlider(
                label: "Smoothing",
                value: $state.smoothingAmount,
                range: 0.1 ... 0.9,
                step: 0.05,
                format: "%.2f"
            )
            .onChange(of: appState.smoothingAmount) { _, newValue in
                pipeline.setSmoothingAmount(newValue)
            }

            TuningSlider(
                label: "Eye Smoothing",
                value: $state.eyeSmoothing,
                range: 0.1 ... 0.9,
                step: 0.05,
                format: "%.2f"
            )
            .onChange(of: appState.eyeSmoothing) { _, newValue in
                pipeline.setEyeSmoothing(newValue)
            }

            TuningSlider(
                label: "Mouth Smoothing",
                value: $state.mouthSmoothing,
                range: 0.1 ... 0.9,
                step: 0.05,
                format: "%.2f"
            )
            .onChange(of: appState.mouthSmoothing) { _, newValue in
                pipeline.setMouthSmoothing(newValue)
            }

            TuningSlider(
                label: "Hand Smoothing",
                value: $state.handSmoothing,
                range: 0.1 ... 0.9,
                step: 0.05,
                format: "%.2f"
            )
            .onChange(of: appState.handSmoothing) { _, newValue in
                pipeline.setHandSmoothing(newValue)
            }

            if appState.rendererType == .procedural {
                TuningSlider(
                    label: "Pupil Deadband",
                    value: $state.proceduralPupilDeadband,
                    range: 0.0 ... 0.3,
                    step: 0.01,
                    format: "%.2f"
                )
                .onChange(of: appState.proceduralPupilDeadband) { _, newValue in
                    pipeline.setProceduralPupilDeadband(newValue)
                }

                TuningSlider(
                    label: "Pupil Smoothing",
                    value: $state.proceduralPupilSmoothing,
                    range: 0.0 ... 0.97,
                    step: 0.01,
                    format: "%.2f"
                )
                .onChange(of: appState.proceduralPupilSmoothing) { _, newValue in
                    pipeline.setProceduralPupilSmoothing(newValue)
                }
            }

            if appState.rendererType == .pixel, appState.spriteDirectoryURL == nil {
                TuningSlider(
                    label: "Mouth Height",
                    value: $state.mouthHeightOffset,
                    range: -0.5 ... 0.5,
                    step: 0.01,
                    format: "%.2f"
                )
                .onChange(of: appState.mouthHeightOffset) { _, newValue in
                    pipeline.setMouthHeightOffset(newValue)
                }
            }

            TuningSlider(
                label: "Audio Sensitivity",
                value: $state.audioMouthSensitivity,
                range: 0.5 ... 5.0,
                step: 0.1,
                format: "%.1f"
            )
            .onChange(of: appState.audioMouthSensitivity) { _, newValue in
                pipeline.setAudioMouthSensitivity(newValue)
            }

            Button("Reset Tuning") {
                appState.resetTuning()
                pipeline.setHeadSensitivity(appState.headSensitivity)
                pipeline.setExpressionSensitivity(appState.expressionSensitivity)
                pipeline.setSmoothingAmount(appState.smoothingAmount)
                pipeline.setEyeSmoothing(appState.eyeSmoothing)
                pipeline.setMouthSmoothing(appState.mouthSmoothing)
                pipeline.setHandSmoothing(appState.handSmoothing)
                pipeline.setProceduralPupilDeadband(appState.proceduralPupilDeadband)
                pipeline.setProceduralPupilSmoothing(appState.proceduralPupilSmoothing)
                pipeline.setMouthHeightOffset(appState.mouthHeightOffset)
                pipeline.setAudioMouthSensitivity(appState.audioMouthSensitivity)
                pipeline.setPixelHeadTiltSensitivity(appState.pixelHeadTiltSensitivity)
                pipeline.setPixelEyeBlinkSensitivity(appState.pixelEyeBlinkSensitivity)
                pipeline.setPixelMouthSensitivity(appState.pixelMouthSensitivity)
                pipeline.setPixelEyeGazeSensitivity(appState.pixelEyeGazeSensitivity)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
