// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Available avatar renderer implementations.
enum RendererType: String, CaseIterable, Sendable {
    /// 3D VRM model rendered with RealityKit.
    case vrm = "VRM 3D"

    /// 2D pixel art swapped as full images from variant sprites.
    case pixel = "Pixel 2D"

    /// Procedurally generated avatar (Core Graphics).
    case procedural = "Procedural"

    /// Animated test pattern for debugging.
    case mock = "Test Pattern"
}
