// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreVideo
import Foundation
import Metal
import os
import SceneKit

/// Renders a SceneKit scene offscreen to CVPixelBuffer using Metal.
///
/// Used by VRMAvatarRenderer to capture rendered avatar frames for the virtual camera pipeline.
@MainActor
final class OffscreenRenderer {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "OffscreenRenderer"
    )

    private let device: MTLDevice
    private let renderer: SCNRenderer
    private let width: Int
    private let height: Int
    private var bufferPool: CVPixelBufferPool?

    /// The SceneKit scene to render.
    var scene: SCNScene? {
        get { renderer.scene }
        set { renderer.scene = newValue }
    }

    /// The camera point of view.
    var pointOfView: SCNNode? {
        get { renderer.pointOfView }
        set { renderer.pointOfView = newValue }
    }

    init(
        width: Int32 = ParvitarConstants.defaultWidth,
        height: Int32 = ParvitarConstants.defaultHeight
    ) throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw OffscreenRendererError.noMetalDevice
        }
        self.device = device
        self.width = Int(width)
        self.height = Int(height)

        renderer = SCNRenderer(device: device, options: nil)
        renderer.autoenablesDefaultLighting = true

        bufferPool = PixelBufferHelpers.createPool(width: width, height: height)
        guard bufferPool != nil else {
            throw OffscreenRendererError.bufferPoolCreationFailed
        }

        logger.info("OffscreenRenderer initialized: \(width)x\(height)")
    }

    /// Renders the current scene state to a CVPixelBuffer.
    func render(atTime time: TimeInterval = CACurrentMediaTime()) -> CVPixelBuffer? {
        guard let pool = bufferPool else { return nil }
        guard let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else { return nil }

        // Use snapshot to get the rendered image
        let image = renderer.snapshot(
            atTime: time,
            with: CGSize(width: width, height: height),
            antialiasingMode: .multisampling4X
        )

        // Convert NSImage/CGImage to CVPixelBuffer
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelBuffer
    }

    func cleanup() {
        bufferPool = nil
        renderer.scene = nil
    }
}

enum OffscreenRendererError: Error, LocalizedError {
    case noMetalDevice
    case bufferPoolCreationFailed

    var errorDescription: String? {
        switch self {
        case .noMetalDevice:
            "No Metal-compatible GPU found"
        case .bufferPoolCreationFailed:
            "Failed to create CVPixelBufferPool"
        }
    }
}
