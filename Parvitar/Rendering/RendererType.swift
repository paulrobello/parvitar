// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Available avatar renderer implementations.
enum RendererType: String, CaseIterable, Sendable {
    /// 3D VRM model rendered with SceneKit.
    case vrm = "VRM 3D"

    /// 2D pixel art sprites composited from variants.
    case pixel = "Pixel 2D"

    /// Procedurally generated avatar (Core Graphics).
    case procedural = "Procedural"

    /// Animated test pattern for debugging.
    case mock = "Test Pattern"
}
