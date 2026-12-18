// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreVideo
import Foundation
import os
import simd

/// Renders a procedurally generated avatar using Core Graphics.
@MainActor
final class ProceduralAvatarRenderer: AvatarRenderer {
    // MARK: - AvatarRenderer Protocol

    let name = "Procedural Avatar"
    private(set) var isReady = true
    let outputSize: (width: Double, height: Double)

    // MARK: - Configuration

    /// Whether to mirror horizontal movements.
    var mirrorMode = true

    /// Active procedural style.
    var style: ProceduralStyle = .sketchHappy

    /// Line rendering style.
    var drawingStyle: ProceduralDrawingStyle = .sketch

    /// Stroke color.
    var color: NSColor = .yellow

    /// Hand/finger color.
    var handColor: NSColor = .yellow

    /// Head fill color.
    var headFillColor: NSColor = .black

    /// Eye background color.
    var eyeBackgroundColor: NSColor = .init(
        calibratedRed: 0.82,
        green: 0.90,
        blue: 0.95,
        alpha: 1.0
    )

    /// Eye pupil color.
    var eyePupilColor: NSColor = .init(
        calibratedRed: 0.10,
        green: 0.18,
        blue: 0.95,
        alpha: 1.0
    )

    /// Eye stroke color.
    var eyeStrokeColor: NSColor = .yellow

    /// Hair color.
    var hairColor: NSColor = .init(
        calibratedRed: 0.78,
        green: 0.47,
        blue: 0.00,
        alpha: 1.0
    )

    /// Mouth color.
    var mouthColor: NSColor = .yellow

    /// Mouth fill color.
    var mouthFillColor: NSColor = .init(
        calibratedRed: 0.20,
        green: 0.02,
        blue: 0.00,
        alpha: 1.0
    )

    /// Necktie color.
    var necktieColor: NSColor = .red

    /// Antenna color.
    var antennaColor: NSColor = .green

    /// Glasses color.
    var glassesColor: NSColor = .init(
        calibratedRed: 0.43,
        green: 0.40,
        blue: 0.00,
        alpha: 1.0
    )

    /// Glasses lens fill color.
    var glassesFillColor: NSColor = .clear

    /// Earrings color.
    var earringsColor: NSColor = .init(
        calibratedRed: 1.00,
        green: 0.54,
        blue: 0.00,
        alpha: 1.0
    )

    /// Necklace chain/medallion color.
    var necklaceColor: NSColor = .init(
        calibratedRed: 0.93,
        green: 0.78,
        blue: 0.24,
        alpha: 1.0
    )

    /// Beanie hat color.
    var beanieColor: NSColor = .init(
        calibratedRed: 0.20,
        green: 0.20,
        blue: 0.20,
        alpha: 1.0
    )

    /// DH headphone color.
    var dhHeadphoneColor: NSColor = .init(
        calibratedRed: 0.10,
        green: 0.11,
        blue: 0.14,
        alpha: 1.0
    )

    /// Eye size multiplier.
    var eyeSizeMultiplier: CGFloat = 3.5

    /// Pupil size multiplier.
    var pupilSizeMultiplier: CGFloat = 2.1

    /// Hand size multiplier.
    var handSizeMultiplier: CGFloat = 1.0

    /// Arm thickness multiplier.
    var armThicknessMultiplier: CGFloat = 2.0

    /// Headline thickness multiplier.
    var headLineThicknessMultiplier: CGFloat = 1.0

    /// Eye stroke thickness multiplier.
    var eyeStrokeThicknessMultiplier: CGFloat = 1.0

    /// Whether eyes should snap to fully open/closed (legacy behavior).
    var useBinaryEyeState: Bool = false

    /// Pupil tracking deadband to suppress micro-jitter.
    var pupilGazeDeadband: CGFloat = 0.04

    /// Pupil tracking smoothing factor (higher = smoother, lower = more responsive).
    var pupilGazeSmoothing: CGFloat = 0.84

    /// Mouth size multiplier.
    var mouthSizeMultiplier: CGFloat = 1.5

    /// Mouth width multiplier.
    var mouthWidthMultiplier: CGFloat = 1.5

    /// Mouth vertical height offset (-1.0 to 1.0).
    /// Positive moves up, negative moves down.
    var mouthHeightOffset: CGFloat = -0.15

    /// Hair style.
    var hairStyle: ProceduralHairStyle = .spikes

    /// Whether spike hair triangles are filled.
    var fillSpikeHair: Bool = false

    /// Hand style.
    var handStyle: ProceduralHandStyle = .cartoon

    /// Camera zoom multiplier (0.3 - 3.0).
    var cameraZoom: CGFloat = 1.0

    /// Camera vertical offset (-0.5 to 0.5).
    var cameraHeightOffset: CGFloat = 0.0

    /// Whether to show a necktie.
    var showNecktie: Bool = true

    /// Whether to show antennae.
    var showAntennae: Bool = false

    /// Whether to show glasses.
    var showGlasses: Bool = true

    /// Whether to show dangling earrings.
    var showEarrings: Bool = false

    /// Whether to show a necklace and medallion.
    var showNecklace: Bool = false

    /// Whether to show a beanie hat.
    var showBeanie: Bool = false

    /// Whether to show DH headphones.
    var showDHHeadphones: Bool = false

    /// Whether DH headphones include a boom microphone.
    var showDHHeadphoneMicrophone: Bool = false

    /// Background rendering mode.
    var backgroundMode: BackgroundMode = .solidColor

    /// Solid background color.
    var backgroundColor: NSColor = .black

    /// Custom background image URL.
    var backgroundImageURL: URL? {
        didSet { loadBackgroundImage() }
    }

    /// Runtime hand-mapping calibration for procedural avatar alignment.
    var handCalibration: ProceduralHandCalibration = .identity

    // MARK: - State

    var currentData = BlendshapeData.empty
    private var bufferPool: CVPixelBufferPool?
    var backgroundCGImage: CGImage?
    var frameCount: UInt64 = 0
    var currentFaceRadius: CGFloat = 0
    var smoothedAccessoryVelocity: CGPoint = .zero
    var smoothedPupilGaze: CGPoint = .zero
    var lastFeatureOffset: CGPoint?
    var lastHeadRotation: HeadRotationSnapshot?

    struct RopeSegment {
        var pos: CGPoint
        var prevPos: CGPoint
    }

    struct HeadRotationSnapshot {
        var pitch: CGFloat
        var yaw: CGFloat
        var roll: CGFloat
    }

    struct SpikeTipSpring {
        var tip: CGPoint
        var velocity: CGPoint
    }

    var leftArmRope: [RopeSegment] = []
    var rightArmRope: [RopeSegment] = []
    var necktieRope: [RopeSegment] = []
    var leftAntennaRope: [RopeSegment] = []
    var rightAntennaRope: [RopeSegment] = []
    var leftEarringRope: [RopeSegment] = []
    var rightEarringRope: [RopeSegment] = []
    var necklaceRope: [RopeSegment] = []
    var hairRopes: [[RopeSegment]] = []
    var spikeHairSprings: [SpikeTipSpring] = []
    var handCalibrationSamples: [ProceduralHandCalibrationPoint: CGPoint] = [:]
    struct WristCalibrationSample {
        var wrist: SIMD2<Float>
        var faceBounds: SIMD4<Float>
    }

    var recentWristSamples: [WristCalibrationSample] = []
    let ropeSegmentCount = 8
    let armGravity: CGFloat = -0.5
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ProceduralAvatarRenderer"
    )

    // MARK: - Init

    init(
        width: Double = Double(ParvitarConstants.defaultWidth),
        height: Double = Double(ParvitarConstants.defaultHeight)
    ) {
        outputSize = (width, height)
        bufferPool = PixelBufferHelpers.createPool(width: Int32(width), height: Int32(height))
    }

    /// Converts blink amount to eye openness where 1 is fully open and 0 is fully closed.
    nonisolated static func eyeOpenness(fromBlink blink: CGFloat, useBinaryEyeState: Bool = false) -> CGFloat {
        let openness = max(0.0, min(1.0, 1.0 - blink))
        guard useBinaryEyeState else { return openness }
        return openness < 0.5 ? 0.0 : 1.0
    }

    // MARK: - AvatarRenderer Methods

    func loadModel(from _: URL) async throws {
        // Procedural renderer doesn't load external models currently.
        isReady = true
    }

    func updateBlendshapes(_ data: BlendshapeData) {
        currentData = data
        storeCalibrationSample(from: data)
    }

    /// Captures the currently tracked wrist for a named calibration point.
    /// Returns false when face/hand tracking data is not currently usable.
    func captureHandCalibrationPoint(
        _ point: ProceduralHandCalibrationPoint,
        sampleCount: Int = 12
    ) -> Bool {
        guard currentFaceRadius > 0 else { return false }
        let renderSize = CGSize(width: outputSize.width, height: outputSize.height)

        let measuredSamples = recentWristSamples.suffix(max(1, sampleCount)).compactMap { sample in
            mapVisionPointToAvatarSpace(
                sample.wrist,
                size: renderSize,
                faceBounds: sample.faceBounds,
                applyCalibration: false
            )
        }

        guard let measured = ProceduralAvatarHands.robustAveragePoint(measuredSamples) else {
            return false
        }

        // The targets are in screen space. Samples and the stored affine transform precede mirroring.
        let target: ProceduralHandCalibrationPoint = switch point {
        case .left where mirrorMode: .right
        case .right where mirrorMode: .left
        default: point
        }
        handCalibrationSamples[target] = measured
        recomputeHandCalibration()
        return true
    }

    /// Resets hand mapping calibration to defaults.
    func resetHandCalibration() {
        handCalibration = .identity
        handCalibrationSamples.removeAll()
        recentWristSamples.removeAll()
    }

    func renderFrame() -> CVPixelBuffer? {
        guard isReady, let pool = bufferPool, let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else { return nil }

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

        // 2. Apply mirror transform if needed
        context.saveGState()
        if mirrorMode {
            context.translateBy(x: CGFloat(width), y: 0)
            context.scaleBy(x: -1, y: 1)
        }

        // 3. Draw the avatar based on style
        switch style {
        case .sketchHappy:
            drawSketchHappy(in: context, size: CGSize(width: width, height: height))
        }

        context.restoreGState()
        frameCount &+= 1

        return pixelBuffer
    }

    func cleanup() {
        backgroundCGImage = nil
        bufferPool = nil
        isReady = false
        currentFaceRadius = 0
        smoothedAccessoryVelocity = .zero
        smoothedPupilGaze = .zero
        lastFeatureOffset = nil
        lastHeadRotation = nil
        spikeHairSprings.removeAll()
        leftEarringRope.removeAll()
        rightEarringRope.removeAll()
        necklaceRope.removeAll()
        handCalibrationSamples.removeAll()
        recentWristSamples.removeAll()
        logger.info("Procedural avatar renderer cleaned up")
    }
}
