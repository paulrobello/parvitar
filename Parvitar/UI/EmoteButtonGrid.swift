// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI
import VRMRealityKit

/// Grid of emote buttons that trigger VRM blendshape presets.
struct EmoteButtonGrid: View {
    @Environment(PipelineManager.self) private var pipeline

    private struct Emote {
        let label: String
        let icon: String
        let preset: ExpressionPreset
    }

    private let emotes: [Emote] = [
        .init(label: "Joy", icon: "face.smiling", preset: .happy),
        .init(label: "Angry", icon: "flame", preset: .angry),
        .init(label: "Sad", icon: "cloud.rain", preset: .sad),
        .init(label: "Fun", icon: "sparkles", preset: .relaxed),
        .init(label: "Blink", icon: "eye.slash", preset: .blink),
        .init(label: "A", icon: "a.circle", preset: .aa),
        .init(label: "I", icon: "i.circle", preset: .ih),
        .init(label: "U", icon: "u.circle", preset: .ou),
        .init(label: "E", icon: "e.circle", preset: .ee),
        .init(label: "O", icon: "o.circle", preset: .oh)
    ]

    private let columns = [
        GridItem(.adaptive(minimum: 60), spacing: 6)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(emotes, id: \.label) { emote in
                Button {
                    pipeline.triggerEmote(emote.preset)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: emote.icon)
                            .font(.system(size: 16))
                        Text(emote.label)
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
