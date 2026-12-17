// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// Headline and checklist that walks the user through setting up the camera extension.
struct ExtensionSetupGuideView<Actions: View>: View {
    let guide: ExtensionSetupGuideModel
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(guide.headline)
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(guide.steps.enumerated()), id: \.element.id) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        marker(step.status, number: index + 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.title)
                                .font(.callout.weight(step.status == .current ? .semibold : .regular))
                            if let detail = step.detail {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }

            actions()
        }
        .padding(8)
        .background(tint, in: RoundedRectangle(cornerRadius: 6))
    }

    private var tint: Color {
        switch guide.phase {
        case .failed: Color.red.opacity(0.1)
        case .needsAppInApplications: Color.orange.opacity(0.12)
        case .ready: Color.green.opacity(0.1)
        default: Color.primary.opacity(0.05)
        }
    }

    @ViewBuilder
    private func marker(_ status: ExtensionSetupGuideModel.Step.Status, number: Int) -> some View {
        switch status {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        case .current:
            if guide.phase == .ready {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text("\(number)")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tint)
            }
        case .pending:
            Text("\(number)")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
