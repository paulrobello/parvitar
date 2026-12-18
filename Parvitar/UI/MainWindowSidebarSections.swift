// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// Camera controls for the main sidebar.
struct MainWindowCameraSection: View {
    @Environment(AppState.self) var appState
    @Environment(PipelineManager.self) var pipeline
    @Binding var isExpanded: Bool

    var body: some View {
        @Bindable var state = appState
        Section(isExpanded: $isExpanded) {
            HStack(spacing: 8) {
                Picker(
                    "Source",
                    selection: Binding(
                        get: { pipeline.cameraManager.selectedCamera?.uniqueID ?? "" },
                        set: { pipeline.setCameraSource($0, appState: appState) }
                    )
                ) {
                    ForEach(pipeline.cameraManager.availableCameras, id: \.uniqueID) { camera in
                        Text(camera.localizedName).tag(camera.uniqueID)
                    }
                }

                Button(pipeline.isCameraCapturing ? "Stop Camera" : "Start Camera") {
                    if pipeline.isCameraCapturing {
                        pipeline.cameraManager.stopCapture()
                        pipeline.isCameraCapturing = false
                        pipeline.clearCameraTracking()
                    } else {
                        try? pipeline.cameraManager.startCapture()
                        pipeline.isCameraCapturing = pipeline.cameraManager.isCapturing
                    }
                }
                .buttonStyle(.bordered)
            }

            Toggle("Fill Light", isOn: $state.useCameraFillLight)
                .toggleStyle(.checkbox)
                .onChange(of: appState.useCameraFillLight) { _, newValue in
                    pipeline.setCameraFillLight(newValue, appState: appState)
                }
                .disabled(!pipeline.cameraManager.isFillLightSupported)
                .help("Enable camera torch/fill light when the selected camera supports it")

            HStack(spacing: 8) {
                Picker("Audio Source", selection: $state.selectedAudioDeviceID) {
                    Text("Default").tag(String?.none)
                    ForEach(pipeline.audioManager.availableDevices) { device in
                        Text(device.name).tag(String?.some(device.id))
                    }
                }
                .onChange(of: appState.selectedAudioDeviceID) { _, newValue in
                    pipeline.setAudioDeviceID(newValue)
                }

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(width: 40, height: 6)

                    Capsule()
                        .fill(pipeline.audioManager.currentVolume > 0.8 ? Color.red : Color.green)
                        .frame(width: CGFloat(pipeline.audioManager.currentVolume) * 40, height: 6)
                }
                .help("Current microphone input level")
            }
            .onAppear {
                pipeline.audioManager.refreshDevices()
            }
        } header: {
            Text("Camera")
        }
    }
}

/// Tracking controls for the main sidebar.
struct MainWindowTrackingSection: View {
    @Environment(AppState.self) var appState
    @Environment(PipelineManager.self) var pipeline
    @Binding var isExpanded: Bool

    var body: some View {
        @Bindable var state = appState
        Section(isExpanded: $isExpanded) {
            let trackingColumns: [GridItem] = [
                GridItem(.flexible(minimum: 140), spacing: 12, alignment: .leading),
                GridItem(.flexible(minimum: 140), spacing: 12, alignment: .leading)
            ]

            LazyVGrid(columns: trackingColumns, alignment: .leading, spacing: 8) {
                Toggle("Mock Tracker", isOn: $state.useMockTracker)

                if !appState.useMockTracker {
                    Toggle("Hand Tracking", isOn: $state.isHandTrackingEnabled)
                        .onChange(of: appState.isHandTrackingEnabled) { _, newValue in
                            pipeline.setHandTrackingEnabled(newValue)
                        }
                        .help("Track hands and gestures for the avatar")

                    Toggle("Glasses Mode", isOn: $state.useGlassesMode)
                        .onChange(of: appState.useGlassesMode) { _, newValue in
                            pipeline.setGlassesMode(newValue)
                        }
                        .help("Relaxes eye tracking for glasses wearers — reduces false blinks and gaze jitter")

                    Toggle("Tracking Stabilization", isOn: $state.useTrackingStabilization)
                        .onChange(of: appState.useTrackingStabilization) { _, newValue in
                            pipeline.setTrackingStabilizationEnabled(newValue)
                        }
                        .help("Holds the last stable pose when tracking jitters or drops, then resumes once stable")

                    Toggle("Audio Mouth", isOn: $state.useAudioDrivenMouth)
                        .onChange(of: appState.useAudioDrivenMouth) { _, newValue in
                            pipeline.setAudioDrivenMouth(newValue, appState: appState)
                        }
                        .help("Uses microphone volume to drive mouth movement")

                    Toggle("Audio Fallback", isOn: $state.useAudioMouthFallback)
                        .onChange(of: appState.useAudioMouthFallback) { _, newValue in
                            pipeline.setAudioMouthFallback(newValue, appState: appState)
                        }
                        .help("Automatically use audio-driven mouth if face tracking is lost")
                }
            }
            .toggleStyle(.checkbox)

            if !appState.useMockTracker, !pipeline.microphoneAuthorized {
                HStack {
                    Image(systemName: "mic.slash.fill")
                        .foregroundStyle(.red)
                    Text("No Mic Access")
                        .font(.caption)
                    Spacer()
                    Button("Request") {
                        Task {
                            pipeline.microphoneAuthorized = await MicrophonePermissions.requestAccess()
                            if pipeline.microphoneAuthorized, appState.useAudioDrivenMouth || appState.useAudioMouthFallback {
                                pipeline.requestMicrophoneAndStartAudio()
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(4)
                .background(Color.red.opacity(0.1))
                .cornerRadius(4)
            }
        } header: {
            Text("Tracking")
        }
    }
}

/// Rendering controls for the main sidebar.
struct MainWindowRenderingSection: View {
    @Environment(AppState.self) var appState
    @Environment(PipelineManager.self) var pipeline
    @Binding var isExpanded: Bool

    var body: some View {
        @Bindable var state = appState
        Section(isExpanded: $isExpanded) {
            Picker("Renderer", selection: $state.rendererType) {
                ForEach(RendererType.allCases, id: \.self) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Toggle("Real Camera Passthrough", isOn: $state.useRealCameraPassthrough)
                .onChange(of: appState.useRealCameraPassthrough) { _, newValue in
                    pipeline.setRealCameraPassthrough(newValue, appState: appState)
                }
                .help("Show physical camera feed in local preview only; virtual camera output always stays avatar/fallback")

            Toggle("Mirror Mode", isOn: $state.useMirrorMode)
                .onChange(of: appState.useMirrorMode) { _, newValue in
                    pipeline.setMirrorMode(newValue)
                }

            Toggle("Symmetric Blink", isOn: $state.useSymmetricBlink)
                .onChange(of: appState.useSymmetricBlink) { _, newValue in
                    pipeline.setSymmetricBlink(newValue)
                }
                .help("Both eyes blink together using the average value")
                .disabled(appState.useArtificialBlink)

            Toggle("Artificial Blink", isOn: $state.useArtificialBlink)
                .onChange(of: appState.useArtificialBlink) { _, newValue in
                    pipeline.setArtificialBlink(newValue)
                }
                .help("Replace tracked blinks with automatic blinks while keeping gaze tracking")
                .disabled(appState.rendererType == .pixel && appState.pixelManualOverride)

            Toggle("Blendshape Debug", isOn: $state.showBlendshapeDebug)

            Toggle("Hand Overlay", isOn: $state.showHandTrackingOverlay)
                .help("Draw hand joints/bones over the preview for tracking debugging")
        } header: {
            Text("Rendering")
        }
    }
}
