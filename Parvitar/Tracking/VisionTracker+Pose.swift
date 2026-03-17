// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import Vision

enum VisionTrackerPoseMapping {
    struct Context {
        var neutralFaceWidth: Float
        var noseXOffsetBaseline: Float
        var noseToEyeBaseline: Float
    }

    static func estimateTranslation(
        from observation: VNFaceObservation,
        context: Context
    ) -> SIMD3<Float> {
        let bounds = observation.boundingBox
        let centerX = Float(bounds.midX)
        let centerY = Float(bounds.midY)
        let width = Float(bounds.width)

        let tx = (centerX - 0.5) * 0.35
        let ty = (centerY - 0.5) * 0.30

        let neutralWidth = max(context.neutralFaceWidth, 0.12)
        let scaleRatio = neutralWidth / max(width, 0.001)
        let tz = clamp((scaleRatio - 1.0) * 0.55, -0.35, 0.35)

        return SIMD3<Float>(tx, ty, tz)
    }

    static func estimateYaw(
        from landmarks: VNFaceLandmarks2D,
        observation: VNFaceObservation,
        context: Context
    ) -> Float {
        if let visionYaw = observation.yaw?.floatValue, abs(visionYaw) > 0.001 {
            return visionYaw
        }

        guard let nose = landmarks.nose,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye
        else {
            return 0
        }

        let noseCenterX = Float(averageX(nose.normalizedPoints))
        let leftEyeCenterX = Float(averageX(leftEye.normalizedPoints))
        let rightEyeCenterX = Float(averageX(rightEye.normalizedPoints))
        let eyeCenterX = (leftEyeCenterX + rightEyeCenterX) / 2

        let offset = noseCenterX - eyeCenterX
        let deviation = offset - context.noseXOffsetBaseline
        let yaw = deviation * 6.0
        return clamp(yaw, -.pi / 3, .pi / 3)
    }

    static func estimatePitch(
        from landmarks: VNFaceLandmarks2D,
        observation: VNFaceObservation,
        context: Context
    ) -> Float {
        if let visionPitch = observation.pitch?.floatValue, abs(visionPitch) > 0.001 {
            return visionPitch
        }

        guard let nose = landmarks.nose,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye
        else {
            return 0
        }

        let nosePts = nose.normalizedPoints
        let leftEyePts = leftEye.normalizedPoints
        let rightEyePts = rightEye.normalizedPoints

        guard !nosePts.isEmpty, !leftEyePts.isEmpty, !rightEyePts.isEmpty else { return 0 }

        let noseTipY = nosePts.map(\.y).min() ?? 0
        let eyeMidY = (averageY(leftEyePts) + averageY(rightEyePts)) / 2

        let noseToEyeDist = Float(eyeMidY - noseTipY)
        let deviation = noseToEyeDist - context.noseToEyeBaseline
        let pitch = deviation * 10.0
        return clamp(pitch, -.pi / 3, .pi / 3)
    }

    private static func averageX(_ points: [CGPoint]) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        return points.map(\.x).reduce(0, +) / CGFloat(points.count)
    }

    private static func averageY(_ points: [CGPoint]) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        return points.map(\.y).reduce(0, +) / CGFloat(points.count)
    }

    private static func clamp(_ value: Float, _ minValue: Float, _ maxValue: Float) -> Float {
        Swift.min(Swift.max(value, minValue), maxValue)
    }
}
