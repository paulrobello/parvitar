// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreVideo
import Foundation
import ImageIO

/// Errors specific to the pixel avatar renderer.
enum PixelAvatarError: LocalizedError {
    case missingBaseSprite

    var errorDescription: String? {
        switch self {
        case .missingBaseSprite:
            "base.png not found in sprite directory"
        }
    }
}

/// Manual head tilt override for pixel renderer.
enum PixelManualHeadTilt: String, CaseIterable, Sendable {
    case neutral = "Neutral"
    case left = "Tilt Left"
    case right = "Tilt Right"
}

/// Manual eye state override for pixel renderer.
enum PixelManualEyes: String, CaseIterable, Sendable {
    case neutral = "Blank"
    case closed = "Closed"
    case half = "Half"
    case left = "Look Left"
    case right = "Look Right"
}

/// Manual mouth state override for pixel renderer.
enum PixelManualMouth: String, CaseIterable, Sendable {
    case neutral = "Blank"
    case open = "Open"
    case smile = "Smile"
    case sad = "Sad"
}

/// Manual expression override for pixel renderer.
enum PixelManualExpression: String, CaseIterable, Sendable {
    case neutral = "None"
    case surprised = "Surprised"
    case angry = "Angry"
}

/// The bundled portrait has registered features. User folders retain full-sprite swaps.
@MainActor
final class PixelAvatarRenderer: AvatarRenderer {
    // MARK: - AvatarRenderer Protocol

    let name = "Pixel Avatar"
    private(set) var isReady = false
    let outputSize: (width: Double, height: Double)

    // MARK: - Configuration

    /// Whether to mirror horizontal movements.
    var mirrorMode = true

    /// Head tilt sensitivity multiplier.
    var headTiltSensitivity: Float = 4.0

    /// Eye blink sensitivity multiplier.
    var eyeBlinkSensitivity: Float = 1.0

    /// Eye gaze (look left/right) sensitivity multiplier.
    var eyeGazeSensitivity: Float = 1.5

    /// Mouth open sensitivity multiplier.
    var mouthSensitivity: Float = 0.5

    /// Mouth vertical height offset (-0.5 to 0.5).
    /// Positive moves up, negative moves down.
    var mouthHeightOffset: Float = -0.1

    /// Camera zoom multiplier (0.3 - 3.0).
    var cameraZoom: Float = 1.0

    /// Camera vertical offset (-0.5 to 0.5).
    var cameraHeightOffset: Float = 0.0

    /// When true, bypasses tracking and uses manual feature controls.
    var manualOverride = false

    /// Manual head tilt state when manualOverride is enabled.
    var manualHeadTilt: PixelManualHeadTilt = .neutral

    /// Manual eye state when manualOverride is enabled.
    var manualEyes: PixelManualEyes = .neutral

    /// Manual mouth state when manualOverride is enabled.
    var manualMouth: PixelManualMouth = .neutral

    /// Manual expression when manualOverride is enabled.
    var manualExpression: PixelManualExpression = .neutral

    /// Background rendering mode.
    var backgroundMode: BackgroundMode = .solidColor

    /// Solid background color.
    var backgroundColor: NSColor = .black

    /// Custom background image URL.
    var backgroundImageURL: URL? {
        didSet { loadBackgroundImage() }
    }

    private var baseImage: CGImage?
    private var portrait: PixelPortrait?
    private var variants: [String: CGImage] = [:]

    // MARK: - State

    private var currentData = BlendshapeData.empty
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private var bufferPool: CVPixelBufferPool?
    private var backgroundCGImage: CGImage?

    // MARK: - Init

    init(
        width: Double = Double(ParvitarConstants.defaultWidth),
        height: Double = Double(ParvitarConstants.defaultHeight)
    ) {
        outputSize = (width, height)
        bufferPool = PixelBufferHelpers.createPool(width: Int32(width), height: Int32(height))
    }

    // MARK: - AvatarRenderer Methods

    func loadModel(from url: URL) async throws {
        let spriteDir: URL = if url.hasDirectoryPath {
            url
        } else {
            url.deletingLastPathComponent()
        }

        let accessing = spriteDir.startAccessingSecurityScopedResource()
        defer { if accessing { spriteDir.stopAccessingSecurityScopedResource() } }
        if let image = loadCGImage(from: spriteDir.appendingPathComponent("pixel_portrait.png")),
           let hands = loadCGImage(from: spriteDir.appendingPathComponent("pixel_hands.png")),
           let rig = PixelPortrait(base: image, hands: hands) {
            baseImage = image
            portrait = rig
            variants.removeAll()
        } else {
            guard let base = loadCGImage(from: spriteDir.appendingPathComponent("base.png")) else {
                throw PixelAvatarError.missingBaseSprite
            }
            baseImage = base
            portrait = nil
            variants.removeAll()
            for name in [
                "eyes_closed", "eyes_half", "eyes_left", "eyes_right", "mouth_open", "mouth_smile", "mouth_sad",
                "expression_surprised", "expression_angry", "blink_talking", "head_tilt_left", "head_tilt_right"
            ] {
                variants[name] = loadCGImage(from: spriteDir.appendingPathComponent(name + ".png"))
            }
        }
        if bufferPool == nil {
            bufferPool = PixelBufferHelpers.createPool(width: Int32(outputSize.width), height: Int32(outputSize.height))
            loadBackgroundImage()
        }
        isReady = true
    }

    func updateBlendshapes(_ data: BlendshapeData) {
        currentData = data
    }

    func renderFrame() -> CVPixelBuffer? {
        guard isReady, let base = baseImage, let pool = bufferPool,
              let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else { return nil }

        let width = Int(outputSize.width)
        let height = Int(outputSize.height)

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        drawBackground(in: context, size: CGSize(width: width, height: height))
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        if mirrorMode {
            context.translateBy(x: CGFloat(width), y: 0)
            context.scaleBy(x: -1, y: 1)
        }

        let data = manualOverride ? BlendshapeData.empty : currentData
        let pose = PixelPose(renderer: self, data: data)
        let translation = data.headTranslation
        let zoom = CGFloat(cameraZoom) * max(0.85, min(1.2, 1 - CGFloat(translation.z) * 0.25))
        let x = CGFloat(width) * (0.5 + CGFloat(translation.x) * 0.22)
        let y = CGFloat(height) * (0.5 + CGFloat(cameraHeightOffset) + CGFloat(translation.y) * 0.16)
        if let portrait {
            let scale = CGFloat(height) * zoom / 72
            context.translateBy(x: x.rounded(), y: y.rounded())
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -28.5, y: -30.5)
            portrait.draw(in: context, pose: pose, data: data, mouthHeight: mouthHeightOffset)
        } else {
            let h = CGFloat(height) * zoom
            let w = h * CGFloat(base.width) / CGFloat(base.height)
            let rect = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
            context.draw(customSprite(for: pose, data: data) ?? base, in: rect)
        }
        return pixelBuffer
    }

    func cleanup() {
        baseImage = nil
        portrait = nil
        variants.removeAll()
        currentData = .empty
        backgroundCGImage = nil
        bufferPool = nil
        isReady = false
    }

    private func customSprite(for pose: PixelPose, data: BlendshapeData) -> CGImage? {
        if data.gestures.contains(.thumbsUp), let image = variants["mouth_smile"] { return image }
        if data.gestures.contains(.peace), let image = variants["expression_surprised"] ?? variants["mouth_smile"] { return image }
        if data.gestures.contains(.point), let image = variants["expression_angry"] { return image }
        if data.gestures.contains(.openPalm), let image = variants["eyes_half"] { return image }

        let blink = max(pose.leftBlink, pose.rightBlink)
        if blink > 0.58, pose.mouth == .open, let image = variants["blink_talking"] { return image }
        if blink > 0.58, let image = variants["eyes_closed"] { return image }
        if abs(pose.roll) > 0.08, let image = variants[pose.roll < 0 ? "head_tilt_left" : "head_tilt_right"] { return image }
        if pose.expression == .surprised, let image = variants["expression_surprised"] { return image }
        if pose.expression == .angry, let image = variants["expression_angry"] { return image }
        if pose.mouth == .open, let image = variants["mouth_open"] { return image }
        if blink > 0.2, let image = variants["eyes_half"] { return image }
        if abs(pose.gaze) > 0.5, let image = variants[pose.gaze < 0 ? "eyes_left" : "eyes_right"] { return image }
        if pose.mouth == .smile { return variants["mouth_smile"] }
        if pose.mouth == .sad { return variants["mouth_sad"] }
        return nil
    }

    private func drawBackground(in context: CGContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)

        context.saveGState()
        defer { context.restoreGState() }
        context.setBlendMode(.copy)
        switch backgroundMode {
        case .solidColor:
            context.setFillColor(backgroundColor.cgColor)
            context.fill(rect)

        case .greenScreen:
            context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
            context.fill(rect)

        case .customImage:
            if let bgImage = backgroundCGImage {
                context.draw(bgImage, in: rect)
            } else {
                context.setFillColor(backgroundColor.cgColor)
                context.fill(rect)
            }

        case .transparent:
            context.clear(rect)
        }
    }

    private func loadBackgroundImage() {
        guard let url = backgroundImageURL else {
            backgroundCGImage = nil
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        backgroundCGImage = loadCGImage(from: url)
    }

    private func loadCGImage(from url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            return nil
        }
        return image
    }
}
