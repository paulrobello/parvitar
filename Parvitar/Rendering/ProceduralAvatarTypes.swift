// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Styles of procedural avatars.
enum ProceduralStyle: String, CaseIterable, Codable, Sendable {
    case sketchHappy = "Sketch Happy"
}

/// Drawing line style for procedural avatars.
enum ProceduralDrawingStyle: String, CaseIterable, Codable, Sendable {
    case sketch = "Sketch"
    case stable = "Stable"
}

/// Hair styles for procedural avatars.
enum ProceduralHairStyle: String, CaseIterable, Codable, Sendable {
    case none = "None"
    case messy = "Messy"
    case spikes = "Spikes"
    case bob = "Bob"
    case long = "Long"
}

/// Hand rendering styles for procedural avatars.
enum ProceduralHandStyle: String, CaseIterable, Codable, Sendable {
    case cartoon = "Cartoon"
    case wireframe = "Wireframe"
}

/// Named calibration points for procedural hand mapping.
enum ProceduralHandCalibrationPoint: String, CaseIterable, Sendable {
    case top = "Top"
    case left = "Left"
    case right = "Right"
    case chin = "Chin"
}

/// Affine correction applied after procedural hand remapping.
struct ProceduralHandCalibration: Sendable {
    var scaleX: CGFloat = 1.0
    var scaleY: CGFloat = 1.0
    var offsetX: CGFloat = 0.0 // In face-radius units
    var offsetY: CGFloat = 0.0 // In face-radius units

    static let identity = ProceduralHandCalibration()
}
