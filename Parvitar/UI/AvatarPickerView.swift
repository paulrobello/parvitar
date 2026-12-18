// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// File picker for selecting avatar models (VRM files or sprite directories).
struct AvatarPickerView: View {
    @Environment(AppState.self) private var appState
    @Environment(PipelineManager.self) private var pipeline
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch appState.rendererType {
            case .vrm:
                vrmPicker
            case .pixel:
                pixelPicker
            case .procedural:
                proceduralPicker
            case .mock:
                Text("Test pattern — no avatar needed")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }

            if let error = loadError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
        }
    }

    // MARK: - VRM Picker

    @ViewBuilder
    private var vrmPicker: some View {
        let isVRMFileMissing = appState.avatarModelURL.map {
            !FileManager.default.fileExists(atPath: $0.path)
        } ?? false
        VStack(alignment: .leading, spacing: 8) {
            if let url = appState.avatarModelURL {
                HStack {
                    Image(systemName: isVRMFileMissing ? "exclamationmark.triangle.fill" : "person.crop.circle.fill")
                        .foregroundStyle(isVRMFileMissing ? Color.orange : Color.blue)
                    Text(isVRMFileMissing ? "VRM file missing" : url.lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                HStack {
                    Image(systemName: "person.crop.circle")
                        .foregroundStyle(.secondary)
                    Text("Default Avatar")
                        .foregroundStyle(.secondary)
                }
            }

            if isVRMFileMissing {
                Text("The selected VRM moved or was deleted. Click Choose VRM File… to pick it again, or click Use Default for the bundled avatar.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if appState.avatarModelURL == nil {
                Text("Using the bundled default avatar. To add your own, click Choose VRM File… — free models at hub.vroid.com.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Choose VRM File...") {
                    chooseVRMFile()
                }
                .buttonStyle(.bordered)

                if appState.avatarModelURL != nil {
                    Button("Use Default") {
                        useDefaultVRM()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    // MARK: - Pixel Sprite Picker

    private var pixelPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let url = appState.spriteDirectoryURL {
                HStack {
                    Image(systemName: "photo.stack.fill")
                        .foregroundStyle(.green)
                    Text(url.lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                HStack {
                    Image(systemName: "photo.stack")
                        .foregroundStyle(.secondary)
                    Text("Default Sprites")
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Button("Choose Sprite Folder...") {
                    chooseSpriteDirectory()
                }
                .buttonStyle(.bordered)

                if appState.spriteDirectoryURL != nil {
                    Button("Use Default") {
                        useDefaultSprites()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    // MARK: - Procedural Picker

    private var proceduralPicker: some View {
        Text("Procedurally generated from tracking data. Adjust settings in the tuning section below.")
            .foregroundStyle(.secondary)
            .font(.caption)
            .padding(.vertical, 4)
    }

    // MARK: - VRM Actions

    private func chooseVRMFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "vrm") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Select a VRM avatar model"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        loadError = nil
        appState.saveAvatarBookmark(for: url)

        if pipeline.isRunning {
            Task {
                do {
                    try await pipeline.loadAvatarModel(from: url)
                } catch {
                    loadError = error.localizedDescription
                }
            }
        }
    }

    private func useDefaultVRM() {
        loadError = nil
        appState.clearAvatarBookmark()

        if pipeline.isRunning {
            guard let defaultURL = Bundle.main.url(forResource: "default_avatar", withExtension: "vrm") else {
                loadError = "Default avatar not found in bundle"
                return
            }
            Task {
                do {
                    try await pipeline.loadAvatarModel(from: defaultURL)
                } catch {
                    loadError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Pixel Sprite Actions

    private func chooseSpriteDirectory() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Select a folder containing sprite PNGs (base.png, eyes_closed.png, etc.)"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        loadError = nil
        loadSprites(from: url)
    }

    private func loadSprites(from directory: URL?) {
        appState.spriteDirectoryURL = directory
        let url = directory ?? PipelineManager.findDefaultSpriteDirectory()

        if pipeline.isRunning {
            Task {
                do {
                    try await pipeline.loadAvatarModel(from: url)
                } catch {
                    loadError = error.localizedDescription
                }
            }
        }
    }

    private func useDefaultSprites() {
        loadError = nil
        loadSprites(from: nil)
    }
}
