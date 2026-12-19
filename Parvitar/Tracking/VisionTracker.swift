// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreVideo
import Foundation
import os
import QuartzCore
import Vision

/// Face tracking engine using Apple's Vision framework.
///
/// Extracts 76 2D facial landmarks and head pose (pitch/yaw/roll) from webcam frames,
/// then approximates ARKit-compatible blendshape values from landmark geometry.
/// Uses EAR (Eye Aspect Ratio) for blink detection and geometric distances for
/// mouth/brow expressions.
final class VisionTracker: FaceTrackingEngine {
    let name = "Vision Tracker"
    private(set) var isRunning = false
    private(set) var latestData = BlendshapeData.empty
    var onTrackingUpdate: ((BlendshapeData) -> Void)?

    /// Whether hand tracking is enabled.
    var isHandTrackingEnabled: Bool {
        get { tuning.isHandTrackingEnabled }
        set { tuning.isHandTrackingEnabled = newValue }
    }

    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "VisionTracker"
    )

    /// Processing queue for Vision requests (off main thread).
    private let processingQueue = DispatchQueue(
        label: "dev.probello.parvitar.vision",
        qos: .userInteractive
    )

    struct Tuning: Equatable, Sendable {
        var smoothingAmount: Float = 0.8
        var eyeSmoothing: Float = 0.45
        var mouthSmoothing: Float = 0.1
        var handSmoothing: Float = 0.1
        var expressionSensitivity: Float = 2
        var glassesMode = true
        var useSymmetricBlink = true
        var isHandTrackingEnabled = true
    }

    private let requested = OSAllocatedUnfairLock(initialState: Tuning())
    var tuning: Tuning {
        get { requested.withLock { $0 } }
        set { requested.withLock { $0 = newValue } }
    }

    // Only the capture queue mutates the filters and their active configuration.
    private var active = Tuning()
    private var requests = VisionTrackerCapture.makeRequestBundle(isHandTrackingEnabled: true)

    /// Previous blendshape data for smoothing.
    private var previousData: BlendshapeData?
    private let config = VisionTrackerConfig.default

    // MARK: - Smoothing Filters

    /// OneEuroFilters for each blendshape.
    private var blendshapeFilters: [Blendshape: OneEuroFilter1D] = {
        var filters: [Blendshape: OneEuroFilter1D] = [:]
        for blendshape in Blendshape.allCases {
            // Default parameters: minCutoff=1.0, beta=0.007
            // Higher beta makes it more responsive to fast movement.
            let beta: Float = switch blendshape.smoothingRegion {
            case .eye: 0.001 // Eyes need less lag, but more stability
            case .mouth: 0.05 // Mouth needs high responsiveness
            case .other: 0.01
            }
            filters[blendshape] = OneEuroFilter1D(minCutoff: 1.0, beta: beta)
        }
        return filters
    }()

    /// OneEuroFilter for head rotation.
    private let headRotationFilter = OneEuroFilter3D(minCutoff: 0.5, beta: 0.01)

    /// OneEuroFilter for estimated head translation.
    private let headTranslationFilter = OneEuroFilter3D(minCutoff: 0.5, beta: 0.02)

    /// Smooths face-bounds center used by procedural hand-space remapping.
    private let faceBoundsCenterFilter = OneEuroFilter2D(minCutoff: 0.35, beta: 0.01)

    /// Smooths face-bounds size used by procedural hand-space remapping.
    private let faceBoundsSizeFilter = OneEuroFilter2D(minCutoff: 0.35, beta: 0.01)

    /// OneEuroFilters for hand joints.
    private var leftHandFilters: [HandJoint: OneEuroFilter2D] = {
        var filters: [HandJoint: OneEuroFilter2D] = [:]
        for joint in HandJoint.allCases {
            filters[joint] = OneEuroFilter2D(minCutoff: 1.0, beta: 0.05)
        }
        return filters
    }()

    private var rightHandFilters: [HandJoint: OneEuroFilter2D] = {
        var filters: [HandJoint: OneEuroFilter2D] = [:]
        for joint in HandJoint.allCases {
            filters[joint] = OneEuroFilter2D(minCutoff: 1.0, beta: 0.05)
        }
        return filters
    }()

    /// Short hold counters for low-confidence/missing hand joints.
    private var leftJointHoldFrames: [HandJoint: Int] = [:]
    private var rightJointHoldFrames: [HandJoint: Int] = [:]

    /// Calibration baselines (set from first few frames of face detection).
    private var calibration = FaceCalibration()

    /// Number of frames processed for calibration.
    private var calibrationFrameCount = 0

    init() {
        clearHandHoldFrames()
        applySmoothingParameters()
    }

    // MARK: - FaceTrackingEngine

    func start() throws {
        guard !isRunning else { return }
        isRunning = true
        logger.info("Vision tracker started")
    }

    func stop() {
        isRunning = false
        processingQueue.sync {
            resetTracking()
            latestData = .empty
        }
        logger.info("Vision tracker stopped")
    }

    private func resetTracking() {
        previousData = nil
        calibration = FaceCalibration()
        calibrationFrameCount = 0
        clearHandHoldFrames()
        VisionTrackerCapture.resetFilters(
            using: .init(
                blendshapeFilters: blendshapeFilters,
                headRotationFilter: headRotationFilter,
                headTranslationFilter: headTranslationFilter,
                faceBoundsCenterFilter: faceBoundsCenterFilter,
                faceBoundsSizeFilter: faceBoundsSizeFilter,
                leftHandFilters: leftHandFilters,
                rightHandFilters: rightHandFilters
            )
        )
    }

    func processFrame(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval) -> BlendshapeData {
        let result = processingQueue.sync {
            processFrameInternal(pixelBuffer, timestamp: timestamp)
        }
        onTrackingUpdate?(result)
        return result
    }

    private func processFrameInternal(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval) -> BlendshapeData {
        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: .up,
            options: [:]
        )
        let next = tuning
        if next != active {
            if next.isHandTrackingEnabled != active.isHandTrackingEnabled {
                requests = VisionTrackerCapture.makeRequestBundle(isHandTrackingEnabled: next.isHandTrackingEnabled)
                previousData?.leftHand = HandData()
                previousData?.rightHand = HandData()
                clearHandHoldFrames()
                for filter in leftHandFilters.values { filter.reset() }
                for filter in rightHandFilters.values { filter.reset() }
            }
            active = next
            applySmoothingParameters()
        }
        let requestBundle = requests

        do {
            try handler.perform(requestBundle.requests)
        } catch {
            logger.debug("Vision request failed: \(error.localizedDescription)")
            return finishFrame(makeNoFaceData(timestamp: timestamp))
        }

        var data = BlendshapeData.empty
        data.timestamp = timestamp

        // Process Face
        if let observation = requestBundle.landmarkRequest.results?.first,
           let landmarks = observation.landmarks {
            data.isFaceDetected = true
            data.faceBounds = SIMD4<Float>(
                Float(observation.boundingBox.origin.x),
                Float(observation.boundingBox.origin.y),
                Float(observation.boundingBox.size.width),
                Float(observation.boundingBox.size.height)
            )

            // Extract head pose — Vision often returns nil for small angles on macOS,
            // so we use landmark-based estimation as fallback for all axes.
            data.headRotation.x = estimatePitch(from: landmarks, observation: observation)
            data.headRotation.y = estimateYaw(from: landmarks, observation: observation)
            data.headRotation.z = observation.roll?.floatValue ?? 0
            data.headTranslation = estimateTranslation(from: observation)

            // Extract blendshapes from landmarks
            applyLandmarkBlendshapes(from: landmarks, into: &data)

            // Update calibration baselines from early frames
            updateCalibration(from: data, landmarks: landmarks, observation: observation)

            // Apply expression sensitivity multiplier
            let expressionSensitivity = active.expressionSensitivity
            if expressionSensitivity != 1.0 {
                for blendshape in Blendshape.allCases {
                    data[blendshape] = clamp(data[blendshape] * expressionSensitivity, 0, 1)
                }
            }
        } else {
            data = makeNoFaceData(timestamp: timestamp)
        }

        // Process Hands
        if let handObservations = requestBundle.handRequest?.results {
            let candidates = handObservations.compactMap {
                VisionTrackerGestureMapping.makeHandCandidate(from: $0)
            }
            VisionTrackerGestureMapping.assignHands(
                from: candidates,
                previousData: previousData,
                into: &data
            )
        }

        return finishFrame(data)
    }

    private func finishFrame(_ frame: BlendshapeData) -> BlendshapeData {
        var data = frame
        if let prev = previousData {
            data = smoothBlendshapes(current: data, previous: prev)
        }
        updateGestures(&data)

        previousData = data
        latestData = data
        return data
    }

    // MARK: - No Face Detected

    private func makeNoFaceData(timestamp: TimeInterval) -> BlendshapeData {
        VisionTrackerCapture.makeNoFaceData(
            timestamp: timestamp,
            previousData: previousData
        )
    }

    // MARK: - Eye Blendshapes

    private func makeBlendshapeContext() -> VisionTrackerBlendshapeMapping.Context {
        VisionTrackerBlendshapeMapping.Context(
            glassesMode: active.glassesMode,
            useSymmetricBlink: active.useSymmetricBlink,
            leftEyeOpenEAR: calibration.leftEyeOpenEAR,
            rightEyeOpenEAR: calibration.rightEyeOpenEAR,
            previousBlinkLeft: previousData?[.eyeBlinkLeft] ?? 0,
            previousBlinkRight: previousData?[.eyeBlinkRight] ?? 0,
            leftBrowBaseline: calibration.leftBrowBaseline,
            rightBrowBaseline: calibration.rightBrowBaseline,
            innerBrowBaseline: calibration.innerBrowBaseline,
            mouthClosedGap: calibration.mouthClosedGap,
            mouthNeutralRatio: calibration.mouthNeutralRatio,
            mouthNeutralWidth: calibration.mouthNeutralWidth,
            upperLipBaseline: calibration.upperLipBaseline,
            lowerLipBaseline: calibration.lowerLipBaseline,
            leftGazeOffset: calibration.leftGazeOffset,
            rightGazeOffset: calibration.rightGazeOffset
        )
    }

    private func applyLandmarkBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData
    ) {
        let context = makeBlendshapeContext()
        extractEyeBlendshapes(from: landmarks, into: &data, context: context)
        extractBrowBlendshapes(from: landmarks, into: &data, context: context)
        extractMouthBlendshapes(from: landmarks, into: &data, context: context)
        extractGazeBlendshapes(from: landmarks, into: &data, context: context)
    }

    private func extractEyeBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: VisionTrackerBlendshapeMapping.Context
    ) {
        VisionTrackerBlendshapeMapping.extractEyeBlendshapes(
            from: landmarks,
            into: &data,
            context: context
        )
    }

    // MARK: - Brow Blendshapes

    private func extractBrowBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: VisionTrackerBlendshapeMapping.Context
    ) {
        VisionTrackerBlendshapeMapping.extractBrowBlendshapes(
            from: landmarks,
            into: &data,
            context: context
        )
    }

    // MARK: - Mouth Blendshapes

    private func extractMouthBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: VisionTrackerBlendshapeMapping.Context
    ) {
        VisionTrackerBlendshapeMapping.extractMouthBlendshapes(
            from: landmarks,
            into: &data,
            context: context
        )
    }

    // MARK: - Gaze / Eye Look Blendshapes

    private func extractGazeBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: VisionTrackerBlendshapeMapping.Context
    ) {
        VisionTrackerBlendshapeMapping.extractGazeBlendshapes(
            from: landmarks,
            into: &data,
            context: context
        )
    }

    // MARK: - Calibration

    /// Adaptive calibration from neutral face in first N frames.
    private func updateCalibration(
        from _: BlendshapeData,
        landmarks: VNFaceLandmarks2D,
        observation: VNFaceObservation
    ) {
        var calibrationState = VisionTrackerCalibrationMapping.State(
            calibration: calibration,
            calibrationFrameCount: calibrationFrameCount
        )
        let updateResult = VisionTrackerCalibrationMapping.updateCalibration(
            landmarks: landmarks,
            observation: observation,
            frameTarget: config.calibrationFrameTarget,
            state: &calibrationState
        )
        calibration = calibrationState.calibration
        calibrationFrameCount = calibrationState.calibrationFrameCount

        if updateResult.completedFrame {
            logger.info(
                "Calibration complete — leftEAR=\(self.calibration.leftEyeOpenEAR), rightEAR=\(self.calibration.rightEyeOpenEAR)"
            )
            logger.info(
                "Calibration details — mouthRatio=\(self.calibration.mouthNeutralRatio), noseToEye=\(self.calibration.noseToEyeBaseline)"
            )
            logger.info("Calibration details — noseXOffset=\(self.calibration.noseXOffsetBaseline)")
        }
    }

    /// Resets calibration (e.g., when user requests recalibration).
    func recalibrate() {
        processingQueue.sync { resetTracking() }
        logger.info("Calibration reset — will recalibrate from next frames")
    }

    // MARK: - Smoothing

    private func smoothBlendshapes(current: BlendshapeData, previous: BlendshapeData) -> BlendshapeData {
        VisionTrackerSmoothing.smoothBlendshapes(
            current: current,
            previous: previous,
            blendshapeFilters: blendshapeFilters,
            headRotationFilter: headRotationFilter,
            headTranslationFilter: headTranslationFilter,
            faceBoundsCenterFilter: faceBoundsCenterFilter,
            faceBoundsSizeFilter: faceBoundsSizeFilter,
            leftHandFilters: leftHandFilters,
            rightHandFilters: rightHandFilters,
            leftJointHoldFrames: &leftJointHoldFrames,
            rightJointHoldFrames: &rightJointHoldFrames,
            maxJointHoldFrames: config.maxJointHoldFrames,
            faceOverlapExtraHoldFrames: config.faceOverlapExtraHoldFrames,
            strongJointConfidenceThreshold: config.strongJointConfidenceThreshold,
            weakJointConfidenceThreshold: config.weakJointConfidenceThreshold
        )
    }

    // MARK: - Smoothing Configuration

    /// Applies user-facing smoothing sliders to the active One Euro filters.
    private func applySmoothingParameters() {
        VisionTrackerSmoothing.applySmoothingParameters(
            smoothingAmount: active.smoothingAmount,
            eyeSmoothing: active.eyeSmoothing,
            mouthSmoothing: active.mouthSmoothing,
            handSmoothing: active.handSmoothing,
            blendshapeFilters: blendshapeFilters,
            leftHandFilters: leftHandFilters,
            rightHandFilters: rightHandFilters,
            headRotationFilter: headRotationFilter,
            headTranslationFilter: headTranslationFilter
        )
    }

    // MARK: - Head Translation

    private func makePoseContext() -> VisionTrackerPoseMapping.Context {
        VisionTrackerPoseMapping.Context(
            neutralFaceWidth: calibration.neutralFaceWidth,
            noseXOffsetBaseline: calibration.noseXOffsetBaseline,
            noseToEyeBaseline: calibration.noseToEyeBaseline
        )
    }

    /// Estimates head translation from face position and size in the image.
    ///
    /// X/Y are derived from face center offsets from image center.
    /// Z is approximated from face-size change relative to neutral calibration.
    private func estimateTranslation(from observation: VNFaceObservation) -> SIMD3<Float> {
        VisionTrackerPoseMapping.estimateTranslation(
            from: observation,
            context: makePoseContext()
        )
    }

    // MARK: - Gesture Detection

    private func updateGestures(_ data: inout BlendshapeData) {
        VisionTrackerGestureMapping.updateGestures(&data)
    }

    private func clearHandHoldFrames() {
        VisionTrackerSmoothing.clearHandHoldFrames(
            leftJointHoldFrames: &leftJointHoldFrames,
            rightJointHoldFrames: &rightJointHoldFrames
        )
    }

    // MARK: - Head Pose Estimation

    /// Estimates head yaw from landmark geometry when Vision doesn't provide it.
    ///
    /// Uses nose-to-eye-center horizontal asymmetry: when turning right, the nose
    /// shifts right relative to the eye midpoint; when turning left, it shifts left.
    private func estimateYaw(from landmarks: VNFaceLandmarks2D, observation: VNFaceObservation) -> Float {
        VisionTrackerPoseMapping.estimateYaw(
            from: landmarks,
            observation: observation,
            context: makePoseContext()
        )
    }

    /// Estimates head pitch from landmark geometry when Vision doesn't provide it.
    ///
    /// Uses the vertical position of the nose tip relative to the midpoint between
    /// the eyes. When looking up, the nose tip rises relative to the eyes; when
    /// looking down, it drops.
    private func estimatePitch(from landmarks: VNFaceLandmarks2D, observation: VNFaceObservation) -> Float {
        VisionTrackerPoseMapping.estimatePitch(
            from: landmarks,
            observation: observation,
            context: makePoseContext()
        )
    }

    // MARK: - Utilities

    private func clamp(_ value: Float, _ min: Float, _ max: Float) -> Float {
        Swift.min(Swift.max(value, min), max)
    }
}

private struct VisionTrackerConfig {
    var maxJointHoldFrames: Int = 6
    var faceOverlapExtraHoldFrames: Int = 8
    var strongJointConfidenceThreshold: Float = 0.45
    var weakJointConfidenceThreshold: Float = 0.15
    var calibrationFrameTarget: Int = 30

    static let `default` = VisionTrackerConfig()
}

/// Stores baseline measurements from the user's neutral face expression.
struct FaceCalibration {
    /// Baseline EAR for open eyes.
    var leftEyeOpenEAR: Float = 0.25
    var rightEyeOpenEAR: Float = 0.25

    /// Baseline brow-to-eye vertical distance.
    var leftBrowBaseline: Float = 0.12
    var rightBrowBaseline: Float = 0.12
    var innerBrowBaseline: Float = 0.14

    /// Baseline mouth width-to-height ratio at neutral expression.
    var mouthNeutralRatio: Float = 3.0
    var mouthNeutralWidth: Float = 0.35

    /// Baseline inner lip gap when mouth is closed.
    var mouthClosedGap: Float = 0.02

    /// Baseline lip positions.
    var upperLipBaseline: Float = 0.55
    var lowerLipBaseline: Float = 0.45

    /// Baseline nose-to-eye vertical distance ratio (for pitch estimation).
    var noseToEyeBaseline: Float = 0.30

    /// Baseline nose-to-eye horizontal offset (for yaw estimation).
    var noseXOffsetBaseline: Float = 0.0

    /// Baseline eye gaze offsets (pupil center relative to eye center).
    var leftGazeOffset: SIMD2<Float> = .zero
    var rightGazeOffset: SIMD2<Float> = .zero

    /// Baseline face box dimensions for coarse depth estimation.
    var neutralFaceWidth: Float = 0.22
    var neutralFaceHeight: Float = 0.32
}
