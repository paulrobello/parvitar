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
        if let guide = setupGuide {
            ExtensionSetupGuideView(guide: guide) {
                guideActions(guide.phase)
            }
        }

        if let error = pipeline.extensionInstaller.lastError {
            VStack(alignment: .leading, spacing: 6) {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Copy Diagnostics") {
                    copyDiagnostics()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(4)
            .background(Color.red.opacity(0.1))
            .cornerRadius(4)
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
                !pipeline.extensionInstaller.canUninstall ||
                    pipeline.extensionInstaller.installState == .installing ||
                    pipeline.extensionInstaller.installState == .uninstalling
            )
            .help(uninstallHelp)

            Button("Refresh Status") {
                pipeline.extensionInstaller.refreshStatusNow()
            }
            .buttonStyle(.bordered)
            .disabled(
                pipeline.extensionInstaller.installState == .installing ||
                    pipeline.extensionInstaller.installState == .uninstalling
            )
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

    private var uninstallHelp: String {
        let installer = pipeline.extensionInstaller
        if installer.installedBundleVersion == nil {
            return "No camera extension is installed."
        }
        if !installer.canUninstall {
            return "macOS can only uninstall the camera extension build bundled with this app. Install the update first."
        }
        return "Remove the Parvitar camera from this Mac"
    }

    private var setupGuide: ExtensionSetupGuideModel? {
        let installer = pipeline.extensionInstaller
        return ExtensionSetupGuideModel.make(
            installState: installer.installState,
            isRunningFromApplications: isRunningFromApplications,
            hasResolvedStatus: installer.hasResolvedStatus,
            needsUpdate: installer.extensionVersionWarning != nil
        )
    }

    @ViewBuilder
    private func guideActions(_ phase: ExtensionSetupGuideModel.Phase) -> some View {
        switch phase {
        case .readyToInstall, .needsUpdate, .failed:
            Button(phase == .failed ? "Try Again" : "Install Extension") {
                installExtension()
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                pipeline.extensionInstaller.installState == .installing ||
                    pipeline.extensionInstaller.installState == .awaitingApproval ||
                    pipeline.extensionInstaller.installState == .uninstalling
            )
        case .installing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Installing…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        case .awaitingApproval:
            Button("Open System Settings") {
                openSystemSettings()
            }
            .buttonStyle(.borderedProminent)
        case .needsAppInApplications, .ready:
            EmptyView()
        }
    }

    private func installExtension() {
        Task {
            do {
                try await pipeline.extensionInstaller.install()
            } catch {
                // Error is also captured in extensionInstaller.lastError
            }
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func copyDiagnostics() {
        let installer = pipeline.extensionInstaller
        let sections = [
            "Expected extension: \(installer.expectedExtensionVersion)",
            "Installed extension: \(installer.installedExtensionVersion)",
            installer.signingReadinessWarning,
            installer.lastError
        ].compactMap(\.self).filter { !$0.isEmpty }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(sections.joined(separator: "\n\n"), forType: .string)
    }
}
