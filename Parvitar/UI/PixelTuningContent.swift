// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

struct PixelTuningContent: View {
    let appState: AppState
    let pipeline: PipelineManager
    @Binding var isPixelTuningExpanded: Bool
    @Binding var isPixelManualExpanded: Bool

    var body: some View {
        @Bindable var state = appState
        Group {
            CollapsibleGroupBox("Pixel Tuning", isExpanded: $isPixelTuningExpanded) {
                TuningSlider(
                    label: "Head Tilt",
                    value: $state.pixelHeadTiltSensitivity,
                    range: 0.5 ... 10.0,
                    step: 0.1,
                    format: "%.1f"
                )
                .onChange(of: appState.pixelHeadTiltSensitivity) { _, newValue in
                    pipeline.setPixelHeadTiltSensitivity(newValue)
                }

                TuningSlider(
                    label: "Eye Blink",
                    value: $state.pixelEyeBlinkSensitivity,
                    range: 0.5 ... 5.0,
                    step: 0.1,
                    format: "%.1f"
                )
                .onChange(of: appState.pixelEyeBlinkSensitivity) { _, newValue in
                    pipeline.setPixelEyeBlinkSensitivity(newValue)
                }

                TuningSlider(
                    label: "Eye Gaze",
                    value: $state.pixelEyeGazeSensitivity,
                    range: 0.5 ... 5.0,
                    step: 0.1,
                    format: "%.1f"
                )
                .onChange(of: appState.pixelEyeGazeSensitivity) { _, newValue in
                    pipeline.setPixelEyeGazeSensitivity(newValue)
                }

                TuningSlider(
                    label: "Mouth",
                    value: $state.pixelMouthSensitivity,
                    range: 0.5 ... 5.0,
                    step: 0.1,
                    format: "%.1f"
                )
                .onChange(of: appState.pixelMouthSensitivity) { _, newValue in
                    pipeline.setPixelMouthSensitivity(newValue)
                }
            }

            CollapsibleGroupBox("Pixel Manual Control", isExpanded: $isPixelManualExpanded) {
                Toggle("Enable Manual Control", isOn: $state.pixelManualOverride)
                    .onChange(of: appState.pixelManualOverride) { _, newValue in
                        pipeline.setPixelManualOverride(newValue)
                    }

                if appState.pixelManualOverride {
                    Text(appState.spriteDirectoryURL == nil
                        ? "Combine tilt, eyes, mouth, and expression. Tracking pauses for this avatar."
                        : "Custom folders show one matching sprite at a time.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("Head Tilt", selection: $state.pixelManualHeadTilt) {
                        ForEach(PixelManualHeadTilt.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .onChange(of: appState.pixelManualHeadTilt) { _, newValue in
                        pipeline.setPixelManualHeadTilt(newValue)
                    }

                    Picker("Eyes", selection: $state.pixelManualEyes) {
                        ForEach(PixelManualEyes.allCases, id: \.self) { option in
                            Text(option == .neutral ? "Neutral" : option.rawValue).tag(option)
                        }
                    }
                    .onChange(of: appState.pixelManualEyes) { _, newValue in
                        pipeline.setPixelManualEyes(newValue)
                    }

                    Picker("Mouth", selection: $state.pixelManualMouth) {
                        ForEach(PixelManualMouth.allCases, id: \.self) { option in
                            Text(option == .neutral ? "Neutral" : option.rawValue).tag(option)
                        }
                    }
                    .onChange(of: appState.pixelManualMouth) { _, newValue in
                        pipeline.setPixelManualMouth(newValue)
                    }

                    Picker("Expression", selection: $state.pixelManualExpression) {
                        ForEach(PixelManualExpression.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .onChange(of: appState.pixelManualExpression) { _, newValue in
                        pipeline.setPixelManualExpression(newValue)
                    }

                    Button("Reset Manual Controls") {
                        appState.pixelManualHeadTilt = .neutral
                        appState.pixelManualEyes = .neutral
                        appState.pixelManualMouth = .neutral
                        appState.pixelManualExpression = .neutral
                        pipeline.setPixelManualHeadTilt(.neutral)
                        pipeline.setPixelManualEyes(.neutral)
                        pipeline.setPixelManualMouth(.neutral)
                        pipeline.setPixelManualExpression(.neutral)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}
