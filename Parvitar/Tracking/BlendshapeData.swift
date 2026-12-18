// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd

/// All 52 ARKit-compatible face blendshape locations.
///
/// These match the names produced by MediaPipe Face Landmarker and consumed by VRM models.
enum Blendshape: String, CaseIterable, Sendable {
    // MARK: - Eye

    case eyeBlinkLeft
    case eyeLookDownLeft
    case eyeLookInLeft
    case eyeLookOutLeft
    case eyeLookUpLeft
    case eyeSquintLeft
    case eyeWideLeft
    case eyeBlinkRight
    case eyeLookDownRight
    case eyeLookInRight
    case eyeLookOutRight
    case eyeLookUpRight
    case eyeSquintRight
    case eyeWideRight

    // MARK: - Jaw

    case jawForward
    case jawLeft
    case jawRight
    case jawOpen

    // MARK: - Mouth

    case mouthClose
    case mouthFunnel
    case mouthPucker
    case mouthLeft
    case mouthRight
    case mouthSmileLeft
    case mouthSmileRight
    case mouthFrownLeft
    case mouthFrownRight
    case mouthDimpleLeft
    case mouthDimpleRight
    case mouthStretchLeft
    case mouthStretchRight
    case mouthRollLower
    case mouthRollUpper
    case mouthShrugLower
    case mouthShrugUpper
    case mouthPressLeft
    case mouthPressRight
    case mouthLowerDownLeft
    case mouthLowerDownRight
    case mouthUpperUpLeft
    case mouthUpperUpRight

    // MARK: - Brow

    case browDownLeft
    case browDownRight
    case browInnerUp
    case browOuterUpLeft
    case browOuterUpRight

    // MARK: - Cheek & Nose

    case cheekPuff
    case cheekSquintLeft
    case cheekSquintRight
    case noseSneerLeft
    case noseSneerRight

    // MARK: - Tongue

    case tongueOut

    // MARK: - Smoothing Region

    /// Which smoothing region this blendshape belongs to.
    var smoothingRegion: SmoothingRegion {
        switch self {
        case .eyeBlinkLeft, .eyeBlinkRight,
             .eyeLookDownLeft, .eyeLookDownRight,
             .eyeLookInLeft, .eyeLookInRight,
             .eyeLookOutLeft, .eyeLookOutRight,
             .eyeLookUpLeft, .eyeLookUpRight,
             .eyeSquintLeft, .eyeSquintRight,
             .eyeWideLeft, .eyeWideRight:
            .eye
        case .jawForward, .jawLeft, .jawRight, .jawOpen,
             .mouthClose, .mouthFunnel, .mouthPucker,
             .mouthLeft, .mouthRight,
             .mouthSmileLeft, .mouthSmileRight,
             .mouthFrownLeft, .mouthFrownRight,
             .mouthDimpleLeft, .mouthDimpleRight,
             .mouthStretchLeft, .mouthStretchRight,
             .mouthRollLower, .mouthRollUpper,
             .mouthShrugLower, .mouthShrugUpper,
             .mouthPressLeft, .mouthPressRight,
             .mouthLowerDownLeft, .mouthLowerDownRight,
             .mouthUpperUpLeft, .mouthUpperUpRight,
             .tongueOut:
            .mouth
        case .browDownLeft, .browDownRight,
             .browInnerUp, .browOuterUpLeft, .browOuterUpRight,
             .cheekPuff, .cheekSquintLeft, .cheekSquintRight,
             .noseSneerLeft, .noseSneerRight:
            .other
        }
    }
}

/// Smoothing regions for per-region smoothing control.
enum SmoothingRegion: Sendable {
    case eye
    case mouth
    case other
}

/// Hand joint identifiers matching Vision's joint names.
enum HandJoint: String, CaseIterable, Sendable {
    case wrist
    case thumbTip, thumbIP, thumbMP, thumbCMC
    case indexTip, indexDIP, indexPIP, indexMCP
    case middleTip, middleDIP, middlePIP, middleMCP
    case ringTip, ringDIP, ringPIP, ringMCP
    case littleTip, littleDIP, littlePIP, littleMCP
}

/// Hand tracking data for a single hand.
struct HandData: Sendable {
    /// Whether the hand was detected in this frame.
    var isDetected: Bool = false

    /// Classified on the capture queue before gestures from both hands are combined.
    var gestures: Set<HandGesture> = []

    /// Normalized joint positions (x, y) in range [0, 1].
    /// In Vision's coordinate system (origin bottom-left).
    var joints: [HandJoint: SIMD2<Float>] = [:]

    /// Joint confidence in range [0, 1].
    var confidences: [HandJoint: Float] = [:]

    /// Gets a joint position, defaulting to zero if not present.
    subscript(joint: HandJoint) -> SIMD2<Float> {
        get { joints[joint] ?? .zero }
        set { joints[joint] = newValue }
    }

    /// Gets a joint confidence, defaulting to 0 when missing.
    func confidence(for joint: HandJoint) -> Float {
        confidences[joint] ?? 0.0
    }

    /// Sets confidence for a joint.
    mutating func setConfidence(_ value: Float, for joint: HandJoint) {
        confidences[joint] = value
    }
}

/// Hand gestures recognized from tracked joints.
enum HandGesture: String, CaseIterable, Sendable {
    case thumbsUp
    case thumbsDown
    case peace
    case heart
    case point
    case openPalm
}

/// Face and hand tracking data for a single frame.
///
/// Contains 52 blendshape coefficients (0.0–1.0), head pose, and hand data.
struct BlendshapeData: Sendable {
    /// Blendshape coefficients keyed by location. Values in [0.0, 1.0].
    var values: [Blendshape: Float]

    /// Face bounds in normalized Vision coordinates (x, y, width, height).
    var faceBounds: SIMD4<Float>

    /// Head rotation as Euler angles (pitch, yaw, roll) in radians.
    var headRotation: SIMD3<Float>

    /// Head translation (x, y, z) in meters relative to camera.
    var headTranslation: SIMD3<Float>

    /// Tracking data for the left hand.
    var leftHand: HandData = .init()

    /// Tracking data for the right hand.
    var rightHand: HandData = .init()

    /// Active gestures recognized from either hand in the current frame.
    var gestures: Set<HandGesture> = []

    /// Timestamp of the frame this data was extracted from.
    var timestamp: TimeInterval

    /// Whether the face was detected in this frame.
    var isFaceDetected: Bool

    /// Creates empty blendshape data with all values at zero.
    static var empty: BlendshapeData {
        BlendshapeData(
            values: Dictionary(uniqueKeysWithValues: Blendshape.allCases.map { ($0, Float(0.0)) }),
            faceBounds: .zero,
            headRotation: .zero,
            headTranslation: .zero,
            leftHand: HandData(),
            rightHand: HandData(),
            gestures: [],
            timestamp: 0,
            isFaceDetected: false
        )
    }

    /// Gets a blendshape value, defaulting to 0 if not present.
    subscript(blendshape: Blendshape) -> Float {
        get { values[blendshape] ?? 0.0 }
        set { values[blendshape] = newValue }
    }
}
