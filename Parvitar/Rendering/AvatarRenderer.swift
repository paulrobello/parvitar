// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreVideo
import Foundation

/// Protocol for avatar renderers that produce video frames driven by blendshape data.
///
/// Implementations include VRM (3D), pixel sprites (2D), a procedural Core Graphics avatar, and a mock test pattern.
@MainActor
protocol AvatarRenderer: AnyObject {
    /// Human-readable name of the renderer.
    var name: String { get }

    /// Whether the renderer is initialized and ready to produce frames.
    var isReady: Bool { get }

    /// Current output resolution.
    var outputSize: (width: Double, height: Double) { get }

    /// Loads an avatar model from the given URL.
    func loadModel(from url: URL) async throws

    /// Updates the avatar pose with new tracking data.
    func updateBlendshapes(_ data: BlendshapeData)

    /// Renders a single frame and returns it as a CVPixelBuffer.
    func renderFrame() -> CVPixelBuffer?

    /// Cleans up GPU resources.
    func cleanup()
}
