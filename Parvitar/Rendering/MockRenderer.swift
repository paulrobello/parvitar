// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreVideo
import Foundation
import os

/// A mock renderer that generates animated test patterns for pipeline testing.
///
/// Produces scrolling color bars with frame counter overlay.
@MainActor
final class MockRenderer: AvatarRenderer {
    let name = "Mock Renderer"
    private(set) var isReady = true
    let outputSize: (width: Double, height: Double)

    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "MockRenderer"
    )
    private var bufferPool: CVPixelBufferPool?
    private var frameCount: UInt64 = 0

    init(
        width: Double = Double(ParvitarConstants.defaultWidth),
        height: Double = Double(ParvitarConstants.defaultHeight)
    ) {
        outputSize = (width, height)
        bufferPool = PixelBufferHelpers.createPool(width: Int32(width), height: Int32(height))
        if bufferPool == nil {
            logger.error("Failed to create pixel buffer pool")
        }
    }

    func loadModel(from url: URL) async throws {
        // Mock renderer doesn't need a model
        logger.info("MockRenderer ignoring model load: \(url.lastPathComponent)")
    }

    func updateBlendshapes(_: BlendshapeData) {
        // Mock renderer doesn't use blendshapes for test pattern
    }

    func renderFrame() -> CVPixelBuffer? {
        guard let pool = bufferPool else { return nil }
        guard let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else {
            logger.warning("Failed to create pixel buffer from pool")
            return nil
        }

        PixelBufferHelpers.generateTestPattern(pixelBuffer: pixelBuffer, frameNumber: frameCount)
        frameCount += 1

        return pixelBuffer
    }

    func cleanup() {
        bufferPool = nil
        frameCount = 0
    }
}
