// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// Debug overlay showing real-time blendshape values as horizontal bars.
struct BlendshapeDebugView: View {
    let data: BlendshapeData

    @State private var searchText = ""

    private var filteredBlendshapes: [(Blendshape, Float)] {
        let sorted = Blendshape.allCases.map { ($0, data[$0]) }
        if searchText.isEmpty {
            return sorted
        }
        return sorted.filter { $0.0.rawValue.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Blendshapes")
                    .font(.caption.bold())
                Spacer()
                Text(String(format: "P:%.1f° Y:%.1f° R:%.1f°",
                            data.headRotation.x * 180 / .pi,
                            data.headRotation.y * 180 / .pi,
                            data.headRotation.z * 180 / .pi))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(String(format: "TX:%.2f TY:%.2f TZ:%.2f",
                            data.headTranslation.x,
                            data.headTranslation.y,
                            data.headTranslation.z))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("H:\((data.leftHand.isDetected ? 1 : 0) + (data.rightHand.isDetected ? 1 : 0))")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                if !data.gestures.isEmpty {
                    Text(data.gestures.map(\.rawValue).sorted().joined(separator: ","))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 220, alignment: .leading)
                }
                TextField("Filter", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Text(data.isFaceDetected ? "Tracking" : "No Face")
                    .font(.caption)
                    .foregroundStyle(data.isFaceDetected ? .green : .red)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            ScrollView {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 4),
                        GridItem(.flexible(), spacing: 4)
                    ],
                    spacing: 2
                ) {
                    ForEach(filteredBlendshapes, id: \.0) { blendshape, value in
                        BlendshapeBar(name: blendshape.rawValue, value: value)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
        .background(.ultraThinMaterial)
    }
}

/// A single horizontal bar showing a blendshape name and value.
private struct BlendshapeBar: View {
    let name: String
    let value: Float

    var body: some View {
        HStack(spacing: 4) {
            Text(name)
                .font(.system(size: 9, design: .monospaced))
                .frame(width: 110, alignment: .trailing)
                .lineLimit(1)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.secondary.opacity(0.2))

                    RoundedRectangle(cornerRadius: 2)
                        .fill(barColor(for: value))
                        .frame(width: max(0, geometry.size.width * CGFloat(min(value, 1.0))))
                }
            }
            .frame(height: 10)

            Text(String(format: "%.2f", value))
                .font(.system(size: 9, design: .monospaced))
                .frame(width: 30, alignment: .trailing)
        }
        .frame(height: 14)
    }

    private func barColor(for value: Float) -> Color {
        if value > 1.0 {
            .red
        } else if value < 0.3 {
            .blue
        } else if value < 0.7 {
            .green
        } else {
            .orange
        }
    }
}
