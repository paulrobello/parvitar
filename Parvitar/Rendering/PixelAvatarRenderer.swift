// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreVideo
import Foundation
import ImageIO
import os

/// Errors specific to the pixel avatar renderer.
enum PixelAvatarError: LocalizedError {
    case missingBaseSprite
    case invalidSpriteDirectory

    var errorDescription: String? {
        switch self {
        case .missingBaseSprite:
            "base.png not found in sprite directory"
        case .invalidSpriteDirectory:
            "Invalid sprite directory path"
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

/// Renders a 2D pixel art avatar using full-image swaps driven by face tracking data.
///
/// Instead of compositing eye/mouth regions (which causes seam artifacts with
/// AI-generated sprites), the renderer selects the single best-matching variant
/// image each frame based on the current blendshape state. Priority-based
/// selection ensures the most visually important state wins.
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

    /// Expression sensitivity multiplier (for surprised/angry).
    var expressionSensitivity: Float = 1.5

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

    // MARK: - Sprite Assets (full images, no cropping)

    private var baseImage: CGImage?
    private var eyesClosedImage: CGImage?
    private var eyesHalfImage: CGImage?
    private var eyesLeftImage: CGImage?
    private var eyesRightImage: CGImage?
    private var mouthOpenImage: CGImage?
    private var mouthSmileImage: CGImage?
    private var mouthSadImage: CGImage?
    private var expressionSurprisedImage: CGImage?
    private var expressionAngryImage: CGImage?
    private var blinkTalkingImage: CGImage?
    private var headTiltLeftImage: CGImage?
    private var headTiltRightImage: CGImage?

    // MARK: - State

    private var currentData = BlendshapeData.empty
    private var bufferPool: CVPixelBufferPool?
    private var backgroundCGImage: CGImage?

    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "PixelAvatarRenderer"
    )

    // MARK: - Debug Logging

    private var logCounter: Int = 0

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

        logger.info("Loading pixel sprites from: \(spriteDir.path)")

        // Load base sprite (required)
        baseImage = loadCGImage(from: spriteDir.appendingPathComponent("base.png"))
        guard baseImage != nil else {
            throw PixelAvatarError.missingBaseSprite
        }

        loadVariantImages(from: spriteDir)
        let loaded = loadedVariantCount

        isReady = true
        let hasTiltLeft = self.headTiltLeftImage != nil
        let hasTiltRight = self.headTiltRightImage != nil
        logger.info("Pixel avatar loaded — \(loaded) of 12 variants available")
        logger.info("Pixel tilt variants loaded — left=\(hasTiltLeft), right=\(hasTiltRight)")
    }

    func updateBlendshapes(_ data: BlendshapeData) {
        currentData = data
    }

    func renderFrame() -> CVPixelBuffer? {
        guard isReady, let base = baseImage, let pool = bufferPool else { return nil }
        guard let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else { return nil }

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
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        // 1. Draw background
        drawBackground(in: context, size: CGSize(width: width, height: height))

        // 2. Calculate sprite placement (fit to frame height, center horizontally, apply zoom/offset)
        let spriteAspect = CGFloat(base.width) / CGFloat(base.height)
        let viewWidth = CGFloat(width)
        let viewHeight = CGFloat(height)

        let zoomedHeight = viewHeight * CGFloat(cameraZoom)
        let zoomedWidth = zoomedHeight * spriteAspect

        var translationX = CGFloat(currentData.headTranslation.x) * viewWidth * 0.22
        if mirrorMode {
            translationX = -translationX
        }
        let translationY = CGFloat(currentData.headTranslation.y) * viewHeight * 0.16
        let depthZoom = max(0.85, min(1.2, 1.0 - CGFloat(currentData.headTranslation.z) * 0.25))

        let adjustedWidth = zoomedWidth * depthZoom
        let adjustedHeight = zoomedHeight * depthZoom

        let offsetX = (viewWidth - adjustedWidth) / 2 + translationX
        // Apply vertical offsets: mouthHeightOffset (alignment) + cameraHeightOffset (mouse interaction)
        let offsetY = (viewHeight - adjustedHeight) / 2
            + (CGFloat(mouthHeightOffset) + CGFloat(cameraHeightOffset)) * viewHeight
            + translationY

        let spriteRect = CGRect(x: offsetX, y: offsetY, width: adjustedWidth, height: adjustedHeight)

        // 3. Select the best-matching variant image
        let selectedImage: CGImage = if manualOverride {
            manualImage(base: base)
        } else {
            selectImage(base: base)
        }

        // 4. Apply mirror transform if needed
        context.saveGState()

        if mirrorMode {
            context.translateBy(x: CGFloat(width), y: 0)
            context.scaleBy(x: -1, y: 1)
        }

        // 5. Draw the selected sprite
        context.draw(selectedImage, in: spriteRect)

        context.restoreGState()

        return pixelBuffer
    }

    func cleanup() {
        clearLoadedAssets()
        backgroundCGImage = nil
        bufferPool = nil
        isReady = false
        logger.info("Pixel avatar renderer cleaned up")
    }

    // MARK: - Asset Loading

    private func loadVariantImages(from spriteDir: URL) {
        eyesClosedImage = loadVariantImage(named: "eyes_closed.png", from: spriteDir)
        eyesHalfImage = loadVariantImage(named: "eyes_half.png", from: spriteDir)
        eyesLeftImage = loadVariantImage(named: "eyes_left.png", from: spriteDir)
        eyesRightImage = loadVariantImage(named: "eyes_right.png", from: spriteDir)
        mouthOpenImage = loadVariantImage(named: "mouth_open.png", from: spriteDir)
        mouthSmileImage = loadVariantImage(named: "mouth_smile.png", from: spriteDir)
        mouthSadImage = loadVariantImage(named: "mouth_sad.png", from: spriteDir)
        expressionSurprisedImage = loadVariantImage(named: "expression_surprised.png", from: spriteDir)
        expressionAngryImage = loadVariantImage(named: "expression_angry.png", from: spriteDir)
        blinkTalkingImage = loadVariantImage(named: "blink_talking.png", from: spriteDir)
        headTiltLeftImage = loadVariantImage(named: "head_tilt_left.png", from: spriteDir)
        headTiltRightImage = loadVariantImage(named: "head_tilt_right.png", from: spriteDir)
    }

    private func loadVariantImage(named fileName: String, from spriteDir: URL) -> CGImage? {
        loadCGImage(from: spriteDir.appendingPathComponent(fileName))
    }

    private var loadedVariantCount: Int {
        [
            eyesClosedImage, eyesHalfImage, eyesLeftImage, eyesRightImage,
            mouthOpenImage, mouthSmileImage, mouthSadImage,
            expressionSurprisedImage, expressionAngryImage, blinkTalkingImage,
            headTiltLeftImage, headTiltRightImage
        ].compactMap(\.self).count
    }

    private func clearLoadedAssets() {
        baseImage = nil
        eyesClosedImage = nil
        eyesHalfImage = nil
        eyesLeftImage = nil
        eyesRightImage = nil
        mouthOpenImage = nil
        mouthSmileImage = nil
        mouthSadImage = nil
        expressionSurprisedImage = nil
        expressionAngryImage = nil
        blinkTalkingImage = nil
        headTiltLeftImage = nil
        headTiltRightImage = nil
    }

    // MARK: - Manual Override

    /// Returns the image corresponding to manual feature selections.
    /// Priority is deterministic so mixed manual choices produce stable output.
    private func manualImage(base: CGImage) -> CGImage {
        // Combined state: blink while talking
        if manualEyes == .closed, manualMouth == .open, let image = blinkTalkingImage {
            return image
        }

        // Manual tilt takes priority to mirror live renderer behavior.
        if let tiltImage = manualHeadTiltImage() {
            return tiltImage
        }

        if let expressionImage = manualExpressionImage() {
            return expressionImage
        }

        if let eyeImage = manualEyeImage() {
            return eyeImage
        }

        if let mouthImage = manualMouthImage() {
            return mouthImage
        }

        return base
    }

    private func manualHeadTiltImage() -> CGImage? {
        switch manualHeadTilt {
        case .neutral:
            nil
        case .left:
            mirrorMode ? headTiltRightImage : headTiltLeftImage
        case .right:
            mirrorMode ? headTiltLeftImage : headTiltRightImage
        }
    }

    private func manualExpressionImage() -> CGImage? {
        switch manualExpression {
        case .neutral:
            nil
        case .surprised:
            expressionSurprisedImage
        case .angry:
            expressionAngryImage
        }
    }

    private func manualEyeImage() -> CGImage? {
        switch manualEyes {
        case .neutral:
            nil
        case .closed:
            eyesClosedImage
        case .half:
            eyesHalfImage
        case .left:
            mirrorMode ? eyesRightImage : eyesLeftImage
        case .right:
            mirrorMode ? eyesLeftImage : eyesRightImage
        }
    }

    private func manualMouthImage() -> CGImage? {
        switch manualMouth {
        case .neutral:
            nil
        case .open:
            mouthOpenImage
        case .smile:
            mouthSmileImage
        case .sad:
            mouthSadImage
        }
    }

    // MARK: - Image Selection (Priority-Based)

    /// Selects the single best-matching variant image based on current tracking state.
    ///
    /// Priority order ensures the most visually important expression wins:
    /// 1. Combined states (blink + talking)
    /// 2. Full expressions (surprised, angry)
    /// 3. Head tilt (above expressions/mouth — tracker crosstalk causes false values during tilts)
    /// 4. Eyes fully closed
    /// 5. Full expressions (surprised, angry)
    /// 6. Mouth open (talking)
    /// 7. Eye half / gaze direction
    /// 8. Mouth expressions (smile, sad)
    /// 9. Base (neutral)
    private func selectImage(base: CGImage) -> CGImage {
        guard currentData.isFaceDetected else { return base }

        if let gestureImage = gestureOverrideImage() {
            return gestureImage
        }

        let eyeState = determineEyeState()
        let mouthState = determineMouthState()

        // Log head rotation periodically for debugging
        logCounter += 1
        if logCounter % 90 == 0 {
            let roll = currentData.headRotation.z
            logger.debug("headRotation.z=\(roll) * sens=\(self.headTiltSensitivity) = \(roll * self.headTiltSensitivity) (threshold=0.05)")
        }

        // Priority 1: Eyes closed + mouth open → blink while talking
        if eyeState == .closed, mouthState == .open,
           let img = blinkTalkingImage {
            return img
        }

        // Priority 2: Eyes fully closed
        if eyeState == .closed, let img = eyesClosedImage { return img }

        // Priority 3: Head tilt (checked early — tracker crosstalk causes
        //              false expressions and jaw-open during head tilts)
        if let tilt = checkHeadTilt() { return tilt }

        // Priority 4: Full expressions (surprised, angry)
        if let expr = checkFullExpression() {
            return expr
        }

        // Priority 5: Mouth open (talking)
        if mouthState == .open, let img = mouthOpenImage { return img }

        // Priority 6: Eye half-closed / gaze direction
        if eyeState == .half, let img = eyesHalfImage { return img }
        if eyeState == .left, let img = eyesLeftImage { return img }
        if eyeState == .right, let img = eyesRightImage { return img }

        // Priority 7: Mouth expressions
        if mouthState == .smile, let img = mouthSmileImage { return img }
        if mouthState == .sad, let img = mouthSadImage { return img }

        return base
    }

    // MARK: - State Determination

    private enum EyeState {
        case base, closed, half, left, right
    }

    private enum MouthState {
        case base, open, smile, sad
    }

    private func determineEyeState() -> EyeState {
        guard currentData.isFaceDetected else { return .base }

        let blinkSens = eyeBlinkSensitivity
        let blinkAvg = (currentData[.eyeBlinkLeft] + currentData[.eyeBlinkRight]) / 2

        // Blink takes priority over gaze
        if blinkAvg * blinkSens > 0.20 { return .closed }
        if blinkAvg * blinkSens > 0.15 { return .half }

        // Gaze direction (uses separate gaze sensitivity)
        let gazeSens = eyeGazeSensitivity
        let lookLeft = max(currentData[.eyeLookOutLeft], currentData[.eyeLookInRight])
        let lookRight = max(currentData[.eyeLookOutRight], currentData[.eyeLookInLeft])

        if lookLeft * gazeSens > 0.25, lookLeft > lookRight { return .left }
        if lookRight * gazeSens > 0.25, lookRight > lookLeft { return .right }

        return .base
    }

    private func determineMouthState() -> MouthState {
        guard currentData.isFaceDetected else { return .base }

        let mouthSens = mouthSensitivity
        let jawOpen = currentData[.jawOpen] * mouthSens
        let smileAvg = (currentData[.mouthSmileLeft] + currentData[.mouthSmileRight]) / 2 * mouthSens
        let frownAvg = (currentData[.mouthFrownLeft] + currentData[.mouthFrownRight]) / 2 * mouthSens

        if jawOpen > 0.25 { return .open }
        if smileAvg > 0.35 { return .smile }
        if frownAvg > 0.35 { return .sad }

        return .base
    }

    /// Checks for full-expression override (surprised, angry).
    private func checkFullExpression() -> CGImage? {
        let sensitivity = expressionSensitivity

        let eyeWide = (currentData[.eyeWideLeft] + currentData[.eyeWideRight]) / 2
        let browUp = currentData[.browInnerUp]
        if (eyeWide + browUp) * sensitivity > 0.8, let img = expressionSurprisedImage {
            return img
        }

        let browDown = (currentData[.browDownLeft] + currentData[.browDownRight]) / 2
        if browDown * sensitivity > 0.5, let img = expressionAngryImage {
            return img
        }

        return nil
    }

    private func gestureOverrideImage() -> CGImage? {
        let gestures = currentData.gestures

        if gestures.contains(.thumbsUp), let img = mouthSmileImage {
            return img
        }
        if gestures.contains(.peace), let img = expressionSurprisedImage ?? mouthSmileImage {
            return img
        }
        if gestures.contains(.point), let img = expressionAngryImage {
            return img
        }
        if gestures.contains(.openPalm), let img = eyesHalfImage {
            return img
        }
        return nil
    }

    /// Checks if head roll is significant enough to use a tilt variant.
    private func checkHeadTilt() -> CGImage? {
        let roll = currentData.headRotation.z * headTiltSensitivity
        let threshold: Float = 0.05

        if mirrorMode {
            if roll > threshold, let img = headTiltRightImage { return img }
            if roll < -threshold, let img = headTiltLeftImage { return img }
        } else {
            if roll > threshold, let img = headTiltLeftImage { return img }
            if roll < -threshold, let img = headTiltRightImage { return img }
        }

        return nil
    }

    /// Reloads background (call after changing backgroundMode/color/imageURL).
    func updateBackground() {
        // backgroundMode and backgroundColor are read directly in renderFrame.
        // backgroundImageURL triggers loadBackgroundImage via didSet.
    }

    private func drawBackground(in context: CGContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)

        switch backgroundMode {
        case .solidColor:
            context.setFillColor(backgroundColor.cgColor)
            context.fill(rect)

        case .greenScreen:
            context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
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
            logger.debug("Could not load sprite: \(url.lastPathComponent)")
            return nil
        }
        return image
    }
}
