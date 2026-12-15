// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreImage
import CoreVideo
import Metal
import os
import RealityKit

@MainActor
final class OffscreenRenderer {
    let width: Int32
    let height: Int32

    private let logger = Logger(subsystem: ParvitarConstants.logSubsystem, category: "OffscreenRenderer")
    private let renderer: RealityRenderer
    private let texture: MTLTexture
    private let output: RealityRenderer.CameraOutput
    private let pool: CVPixelBufferPool
    private let backgroundQueue: MTLCommandQueue
    private let imageContext: CIContext
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var backgroundImage: CIImage?
    private var pending: DispatchSemaphore?

    init(
        width: Int32 = ParvitarConstants.defaultWidth,
        height: Int32 = ParvitarConstants.defaultHeight,
        content: Entity,
        camera: Entity
    ) throws {
        self.width = width
        self.height = height
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw OffscreenRendererError.noMetalDevice
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(width), height: Int(height), mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        guard let texture = device.makeTexture(descriptor: descriptor),
              let pool = PixelBufferHelpers.createPool(width: width, height: height)
        else {
            throw OffscreenRendererError.noFrameStorage
        }
        self.texture = texture
        self.pool = pool
        backgroundQueue = queue
        imageContext = CIContext(mtlDevice: device)
        output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        renderer = try RealityRenderer()
        renderer.entities.append(content)
        renderer.entities.append(camera)
        renderer.activeCamera = camera
        renderer.cameraSettings.isToneMappingEnabled = false
    }

    func setBackground(color: NSColor, image: CGImage?) {
        backgroundImage = image.map { image in
            let source = CIImage(cgImage: image)
            return source.transformed(by: CGAffineTransform(
                scaleX: CGFloat(width) / source.extent.width,
                y: CGFloat(height) / source.extent.height
            ))
        }
        let srgb = color.usingColorSpace(.sRGB) ?? .black
        // RealityRenderer converts clear colors to linear P3, but the output bytes are consumed as sRGB.
        let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
        let cgColor = CGColor(colorSpace: linearP3, components: [
            srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent
        ]) ?? srgb.cgColor
        renderer.cameraSettings.colorBackground = image == nil ? .color(cgColor) : .outputTexture()
    }

    func render(deltaTime: TimeInterval) -> CVPixelBuffer? {
        if let pending {
            // A timed-out render can still own the texture. Do not reuse it until it finishes.
            guard pending.wait(timeout: .now()) == .success else { return nil }
            self.pending = nil
        }
        guard let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else { return nil }
        if let backgroundImage {
            guard let command = backgroundQueue.makeCommandBuffer() else { return nil }
            imageContext.render(backgroundImage, to: texture, commandBuffer: command,
                                bounds: backgroundImage.extent, colorSpace: colorSpace)
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { return nil }
        }

        let finished = DispatchSemaphore(value: 0)
        do {
            try renderer.updateAndRender(deltaTime: deltaTime, cameraOutput: output,
                                         onComplete: { _ in finished.signal() })
        } catch {
            logger.error("RealityKit frame failed: \(error.localizedDescription)")
            return nil
        }
        guard finished.wait(timeout: .now() + .milliseconds(100)) == .success else {
            pending = finished
            logger.warning("RealityKit frame did not finish before readback deadline")
            return nil
        }

        guard CVPixelBufferLockBaseAddress(pixelBuffer, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        texture.getBytes(base, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                         from: MTLRegionMake2D(0, 0, Int(width), Int(height)), mipmapLevel: 0)
        return pixelBuffer
    }
}

private enum OffscreenRendererError: LocalizedError {
    case noMetalDevice
    case noFrameStorage

    var errorDescription: String? {
        switch self {
        case .noMetalDevice: "No Metal-compatible GPU or command queue found"
        case .noFrameStorage: "Failed to allocate RealityKit frame storage"
        }
    }
}
