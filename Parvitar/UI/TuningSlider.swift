// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

/// A slider that provides a consistent look and feel for tuning parameters.
struct TuningSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(label): \(value, specifier: format)")
                .font(.caption)
            Slider(value: $value, in: range, step: step)
        }
    }
}
