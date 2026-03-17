// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Background rendering modes for the avatar output.
enum BackgroundMode: String, CaseIterable, Sendable {
    /// Solid color background (default: black).
    case solidColor = "Solid Color"

    /// Custom image as background.
    case customImage = "Custom Image"

    /// Green screen (chroma key) for virtual background in video apps.
    case greenScreen = "Green Screen"

    /// Transparent background (alpha = 0). May not work with all video apps.
    case transparent = "Transparent"
}
