// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings view for choosing the avatar's background.
struct BackgroundPickerView: View {
    @Environment(AppState.self) private var appState
    @Environment(PipelineManager.self) private var pipeline

    var body: some View {
        @Bindable var state = appState

        VStack(alignment: .leading, spacing: 8) {
            Picker("Mode", selection: $state.backgroundMode) {
                ForEach(BackgroundMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: appState.backgroundMode) { _, newValue in
                pipeline.setBackgroundMode(newValue)
            }

            switch appState.backgroundMode {
            case .solidColor:
                ColorPicker("Color", selection: Binding(
                    get: { Color(nsColor: appState.backgroundColor) },
                    set: { newColor in
                        appState.backgroundColor = NSColor(newColor)
                        pipeline.setBackgroundColor(NSColor(newColor))
                    }
                ))

            case .customImage:
                if let url = appState.backgroundImageURL {
                    HStack {
                        Image(systemName: "photo.fill")
                            .foregroundStyle(.blue)
                        Text(url.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Button("Choose Image...") {
                    chooseBackgroundImage()
                }
                .buttonStyle(.bordered)

            case .greenScreen:
                Text("Green (#00FF00) background for chroma keying")
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case .transparent:
                Text("Alpha channel set to 0 (may not work with all apps)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Select a background image"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        appState.backgroundImageURL = url
        pipeline.setBackgroundImageURL(url)
    }
}
