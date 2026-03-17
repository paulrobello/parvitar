// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

struct ExtensionControlsContent: View {
    let pipeline: PipelineManager
    let isRunningFromApplications: Bool
    @Binding var virtualCameraFallbackMode: VirtualCameraFallbackMode
    @Binding var virtualCameraFallbackImageURL: URL?
    @Binding var virtualCameraOutputProfile: VirtualCameraOutputProfile
    let virtualCameraTelemetry: VirtualCameraTelemetrySnapshot
    @Binding var virtualCameraFallbackError: String?
    let onChooseFallbackImage: () -> Void
    let onClearFallbackImage: () -> Void

    var body: some View {
        // Warning if not in /Applications
        if !isRunningFromApplications {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("App not in /Applications")
                        .font(.caption.bold())
                    Text("System extensions require the app to be in /Applications/ folder")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .background(Color.orange.opacity(0.1))
            .cornerRadius(6)
        }

        HStack {
            Text("Status")
            Spacer()
            if pipeline.extensionInstaller.installState == .installing ||
                pipeline.extensionInstaller.installState == .uninstalling {
                ProgressView()
                    .controlSize(.small)
            }
            Text(pipeline.extensionInstaller.installState.rawValue)
                .foregroundStyle(.secondary)
        }

        HStack {
            Text("Expected Version")
            Spacer()
            Text(pipeline.extensionInstaller.expectedExtensionVersion)
                .foregroundStyle(.secondary)
        }

        HStack {
            Text("Installed Version")
            Spacer()
            Text(pipeline.extensionInstaller.installedExtensionVersion)
                .foregroundStyle(.secondary)
        }

        if let warning = pipeline.extensionInstaller.extensionVersionWarning {
            Text(warning)
                .font(.caption)
                .foregroundStyle(.orange)
                .textSelection(.enabled)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(4)
        }

        if let signingWarning = pipeline.extensionInstaller.signingReadinessWarning {
            Text(signingWarning)
                .font(.caption)
                .foregroundStyle(.orange)
                .textSelection(.enabled)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(4)
        }

        HStack(spacing: 8) {
            Button("Install Extension") {
                Task {
                    do {
                        try await pipeline.extensionInstaller.install()
                    } catch {
                        // Error is also captured in extensionInstaller.lastError
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                !isRunningFromApplications ||
                    pipeline.extensionInstaller.installState == .installing ||
                    pipeline.extensionInstaller.installState == .awaitingApproval ||
                    pipeline.extensionInstaller.installState == .uninstalling
            )

            Button("Uninstall Extension") {
                Task {
                    do {
                        try await pipeline.extensionInstaller.uninstall()
                    } catch {
                        // Error is also captured in extensionInstaller.lastError
                    }
                }
            }
            .buttonStyle(.bordered)
            .foregroundStyle(.red)
            .disabled(
                pipeline.extensionInstaller.installState == .installing ||
                    pipeline.extensionInstaller.installState == .uninstalling
            )

            Button("Refresh Status") {
                pipeline.extensionInstaller.refreshStatusNow()
            }
            .buttonStyle(.bordered)
            .disabled(
                pipeline.extensionInstaller.installState == .installing ||
                    pipeline.extensionInstaller.installState == .uninstalling
            )
        }

        if pipeline.extensionInstaller.installState == .awaitingApproval {
            Text("Approval required: System Settings > General > Login Items & Extensions > Camera Extensions")
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(4)
                .background(Color.orange.opacity(0.1))
                .cornerRadius(4)
        }

        if let error = pipeline.extensionInstaller.lastError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
                .background(Color.red.opacity(0.1))
                .cornerRadius(4)
        }

        if pipeline.extensionInstaller.installState == .failed {
            Text("Check Xcode console for details")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }

        Divider()

        VStack(alignment: .leading, spacing: 8) {
            Text("No-Feed Fallback")
                .font(.caption.bold())

            Picker("No-Feed Fallback", selection: $virtualCameraFallbackMode) {
                ForEach(VirtualCameraFallbackMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: virtualCameraFallbackMode) { _, newValue in
                VirtualCameraFallbackSettings.saveMode(newValue)
                ParvitarNotification.post(ParvitarNotification.fallbackConfigChanged)
            }

            if virtualCameraFallbackMode == .image {
                if let imageURL = virtualCameraFallbackImageURL {
                    HStack {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                        Text(imageURL.lastPathComponent)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    Text("No fallback image selected. Bars will be used until an image is chosen.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Button("Choose Image...") {
                        onChooseFallbackImage()
                    }
                    .buttonStyle(.bordered)

                    if virtualCameraFallbackImageURL != nil {
                        Button("Clear Image") {
                            onClearFallbackImage()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }

        Divider()

        VStack(alignment: .leading, spacing: 8) {
            Text("Output Profile")
                .font(.caption.bold())

            Picker("Output Profile", selection: $virtualCameraOutputProfile) {
                ForEach(VirtualCameraOutputProfile.allCases) { profile in
                    Text(profile.displayName).tag(profile)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: virtualCameraOutputProfile) { _, newValue in
                VirtualCameraOutputSettings.saveProfile(newValue)
                ParvitarNotification.post(ParvitarNotification.outputProfileChanged)
            }

            Text("Queue drops and fallback counters update once per second.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }

        Divider()

        VStack(alignment: .leading, spacing: 6) {
            Text("Telemetry")
                .font(.caption.bold())

            HStack {
                Text("App Frames Attempted")
                Spacer()
                Text("\(virtualCameraTelemetry.appFramesAttempted)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("App Frames Sent")
                Spacer()
                Text("\(virtualCameraTelemetry.appFramesSent)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Sink Queue Drops")
                Spacer()
                Text("\(virtualCameraTelemetry.appQueueFullDrops)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Sink Enqueue Errors")
                Spacer()
                Text("\(virtualCameraTelemetry.appEnqueueErrors)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Adaptive Stride")
                Spacer()
                Text("\(virtualCameraTelemetry.appAdaptiveStride)x")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Extension Consume Errors")
                Spacer()
                Text("\(virtualCameraTelemetry.extensionConsumeErrors)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Fallback Bars Frames")
                Spacer()
                Text("\(virtualCameraTelemetry.extensionFallbackBarsFrames)")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Fallback Image Frames")
                Spacer()
                Text("\(virtualCameraTelemetry.extensionFallbackImageFrames)")
                    .foregroundStyle(.secondary)
            }
        }

        if let fallbackError = virtualCameraFallbackError {
            Text(fallbackError)
                .font(.caption)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
                .background(Color.red.opacity(0.1))
                .cornerRadius(4)
        }
    }
}
