// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import Vision

enum VisionTrackerBlendshapeMapping {
    struct Context {
        var glassesMode: Bool
        var useSymmetricBlink: Bool
        var leftEyeOpenEAR: Float
        var rightEyeOpenEAR: Float
        var previousBlinkLeft: Float
        var previousBlinkRight: Float
        var leftBrowBaseline: Float
        var rightBrowBaseline: Float
        var innerBrowBaseline: Float
        var mouthClosedGap: Float
        var mouthNeutralRatio: Float
        var mouthNeutralWidth: Float
        var upperLipBaseline: Float
        var lowerLipBaseline: Float
        var leftGazeOffset: SIMD2<Float>
        var rightGazeOffset: SIMD2<Float>
    }

    static func extractEyeBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: Context
    ) {
        let wideScale: Float = context.glassesMode ? 1.0 : 2.0

        var rawBlinkL: Float = 0
        var rawBlinkR: Float = 0
        var leftEAR: Float = 0
        var rightEAR: Float = 0

        if let leftEye = landmarks.leftEye {
            leftEAR = eyeAspectRatio(points: leftEye.normalizedPoints)
            rawBlinkL = earToBlinkValue(
                leftEAR,
                baseline: context.leftEyeOpenEAR,
                glassesMode: context.glassesMode
            )
        }
        if let rightEye = landmarks.rightEye {
            rightEAR = eyeAspectRatio(points: rightEye.normalizedPoints)
            rawBlinkR = earToBlinkValue(
                rightEAR,
                baseline: context.rightEyeOpenEAR,
                glassesMode: context.glassesMode
            )
        }

        func applyHysteresis(current: Float, previous: Float) -> Float {
            let closeThreshold: Float = 0.4
            let openThreshold: Float = 0.6

            if previous < 0.5 {
                return current > closeThreshold ? current : 0.0
            }
            return current < openThreshold ? current : 1.0
        }

        let avg = (rawBlinkL + rawBlinkR) / 2.0
        let asymmetryBoost: Float = context.useSymmetricBlink ? 1.0 : 4.0
        var blinkL = clamp(avg + (rawBlinkL - avg) * asymmetryBoost, 0, 1)
        var blinkR = clamp(avg + (rawBlinkR - avg) * asymmetryBoost, 0, 1)

        blinkL = applyHysteresis(current: blinkL, previous: context.previousBlinkLeft)
        blinkR = applyHysteresis(current: blinkR, previous: context.previousBlinkRight)

        data[.eyeBlinkLeft] = blinkL
        data[.eyeBlinkRight] = blinkR
        data[.eyeSquintLeft] = max(0, blinkL * 0.5 - 0.1)
        data[.eyeSquintRight] = max(0, blinkR * 0.5 - 0.1)
        data[.eyeWideLeft] = max(0, leftEAR / max(context.leftEyeOpenEAR, 0.01) - 1.0) * wideScale
        data[.eyeWideRight] = max(0, rightEAR / max(context.rightEyeOpenEAR, 0.01) - 1.0) * wideScale
    }

    static func extractBrowBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: Context
    ) {
        guard let leftBrow = landmarks.leftEyebrow,
              let rightBrow = landmarks.rightEyebrow,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye else { return }

        let leftBrowPts = leftBrow.normalizedPoints
        let rightBrowPts = rightBrow.normalizedPoints
        let leftEyePts = leftEye.normalizedPoints
        let rightEyePts = rightEye.normalizedPoints

        let leftBrowCenter = averageY(leftBrowPts)
        let leftEyeCenter = averageY(leftEyePts)
        let leftBrowDist = Float(leftBrowCenter - leftEyeCenter)

        let rightBrowCenter = averageY(rightBrowPts)
        let rightEyeCenter = averageY(rightEyePts)
        let rightBrowDist = Float(rightBrowCenter - rightEyeCenter)

        let leftInnerBrow = leftBrowPts.last.map { Float($0.y) } ?? 0
        let rightInnerBrow = rightBrowPts.last.map { Float($0.y) } ?? 0
        let innerBrowHeight = (leftInnerBrow + rightInnerBrow) / 2
        let innerBrowRaise = (innerBrowHeight - Float(leftEyeCenter + rightEyeCenter) / 2 - context.innerBrowBaseline) / 0.08
        data[.browInnerUp] = clamp(innerBrowRaise, 0, 1)

        let leftOuterRaise = (leftBrowDist - context.leftBrowBaseline) / 0.06
        let rightOuterRaise = (rightBrowDist - context.rightBrowBaseline) / 0.06
        data[.browOuterUpLeft] = clamp(leftOuterRaise, 0, 1)
        data[.browOuterUpRight] = clamp(rightOuterRaise, 0, 1)

        data[.browDownLeft] = clamp(-leftOuterRaise * 0.8, 0, 1)
        data[.browDownRight] = clamp(-rightOuterRaise * 0.8, 0, 1)
    }

    static func extractMouthBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: Context
    ) {
        guard let outerLips = landmarks.outerLips,
              let innerLips = landmarks.innerLips else { return }

        let outerPts = outerLips.normalizedPoints
        let innerPts = innerLips.normalizedPoints

        guard let mouth = mouthGeometry(outer: outerPts, inner: innerPts) else { return }
        let mouthHeight = mouth.height
        let mouthWidth = mouth.width
        let innerGap = mouth.gap

        let jawOpenValue = (innerGap - context.mouthClosedGap) / 0.12
        data[.jawOpen] = clamp(jawOpenValue, 0, 1)

        data[.mouthClose] = clamp(1.0 - jawOpenValue * 3, 0, 1)

        let mouthRatio = mouthWidth / max(mouthHeight, 0.001)
        let smileValue = (mouthRatio - context.mouthNeutralRatio) / 2.0
        data[.mouthSmileLeft] = clamp(smileValue, 0, 1)
        data[.mouthSmileRight] = clamp(smileValue, 0, 1)

        let frownValue = (context.mouthNeutralRatio - mouthRatio) / 1.5
        data[.mouthFrownLeft] = clamp(frownValue, 0, 1)
        data[.mouthFrownRight] = clamp(frownValue, 0, 1)

        let puckerValue = (context.mouthNeutralWidth - mouthWidth) / context.mouthNeutralWidth * 2
        data[.mouthPucker] = clamp(puckerValue, 0, 1)

        if jawOpenValue > 0.2, mouthRatio < context.mouthNeutralRatio {
            data[.mouthFunnel] = clamp(jawOpenValue * puckerValue, 0, 1)
        }

        if outerPts.count >= 14 {
            let centerX = mouth.center.x
            let horizontalShift = Float(centerX - 0.5)
            data[.mouthLeft] = clamp(-horizontalShift * 5, 0, 1)
            data[.mouthRight] = clamp(horizontalShift * 5, 0, 1)

            data[.mouthDimpleLeft] = data[.mouthSmileLeft] * 0.5
            data[.mouthDimpleRight] = data[.mouthSmileRight] * 0.5

            let stretchValue = (mouthWidth - context.mouthNeutralWidth) / context.mouthNeutralWidth
            if smileValue < 0.2 {
                data[.mouthStretchLeft] = clamp(stretchValue, 0, 1)
                data[.mouthStretchRight] = clamp(stretchValue, 0, 1)
            }

            let upperLipY = Float(mouth.center.y) + mouthHeight / 2
            let lowerLipY = Float(mouth.center.y) - mouthHeight / 2
            data[.mouthUpperUpLeft] = clamp((upperLipY - context.upperLipBaseline) / 0.04, 0, 1)
            data[.mouthUpperUpRight] = data[.mouthUpperUpLeft]
            data[.mouthLowerDownLeft] = clamp((context.lowerLipBaseline - lowerLipY) / 0.04, 0, 1)
            data[.mouthLowerDownRight] = data[.mouthLowerDownLeft]

            if mouthHeight > 0.001 {
                let rollRatio = innerGap / mouthHeight
                data[.mouthRollLower] = clamp((1.0 - rollRatio) * 1.5 - 0.3, 0, 1)
                data[.mouthRollUpper] = data[.mouthRollLower] * 0.7
            }

            if innerGap < context.mouthClosedGap * 1.2, mouthHeight > context.mouthClosedGap * 0.8 {
                data[.mouthPressLeft] = clamp(0.5 - jawOpenValue * 2, 0, 1)
                data[.mouthPressRight] = data[.mouthPressLeft]
            }

            data[.mouthShrugLower] = clamp((context.lowerLipBaseline - lowerLipY + 0.02) / 0.05, 0, 1)
            data[.mouthShrugUpper] = data[.mouthShrugLower] * 0.5
        }
    }

    static func extractGazeBlendshapes(
        from landmarks: VNFaceLandmarks2D,
        into data: inout BlendshapeData,
        context: Context
    ) {
        let gazeSensitivity: Float = context.glassesMode ? 1.5 : 3.0

        if let leftPupil = landmarks.leftPupil, let leftEye = landmarks.leftEye {
            let pupilPt = leftPupil.normalizedPoints.first
            let eyePts = leftEye.normalizedPoints

            if let pupil = pupilPt, eyePts.count >= 4 {
                let eyeCenterX = eyePts.map(\.x).reduce(0, +) / CGFloat(eyePts.count)
                let eyeCenterY = eyePts.map(\.y).reduce(0, +) / CGFloat(eyePts.count)
                let eyeWidth = (eyePts.map(\.x).max() ?? 0) - (eyePts.map(\.x).min() ?? 0)
                let eyeHeight = (eyePts.map(\.y).max() ?? 0) - (eyePts.map(\.y).min() ?? 0)

                if eyeWidth > 0.001, eyeHeight > 0.001 {
                    let hOffset = Float((pupil.x - eyeCenterX) / eyeWidth) - context.leftGazeOffset.x
                    let vOffset = Float((pupil.y - eyeCenterY) / eyeHeight) - context.leftGazeOffset.y

                    data[.eyeLookOutLeft] = clamp(-hOffset * gazeSensitivity, 0, 1)
                    data[.eyeLookInLeft] = clamp(hOffset * gazeSensitivity, 0, 1)
                    data[.eyeLookUpLeft] = clamp(vOffset * gazeSensitivity, 0, 1)
                    data[.eyeLookDownLeft] = clamp(-vOffset * gazeSensitivity, 0, 1)
                }
            }
        }

        if let rightPupil = landmarks.rightPupil, let rightEye = landmarks.rightEye {
            let pupilPt = rightPupil.normalizedPoints.first
            let eyePts = rightEye.normalizedPoints

            if let pupil = pupilPt, eyePts.count >= 4 {
                let eyeCenterX = eyePts.map(\.x).reduce(0, +) / CGFloat(eyePts.count)
                let eyeCenterY = eyePts.map(\.y).reduce(0, +) / CGFloat(eyePts.count)
                let eyeWidth = (eyePts.map(\.x).max() ?? 0) - (eyePts.map(\.x).min() ?? 0)
                let eyeHeight = (eyePts.map(\.y).max() ?? 0) - (eyePts.map(\.y).min() ?? 0)

                if eyeWidth > 0.001, eyeHeight > 0.001 {
                    let hOffset = Float((pupil.x - eyeCenterX) / eyeWidth) - context.rightGazeOffset.x
                    let vOffset = Float((pupil.y - eyeCenterY) / eyeHeight) - context.rightGazeOffset.y

                    data[.eyeLookOutRight] = clamp(hOffset * gazeSensitivity, 0, 1)
                    data[.eyeLookInRight] = clamp(-hOffset * gazeSensitivity, 0, 1)
                    data[.eyeLookUpRight] = clamp(vOffset * gazeSensitivity, 0, 1)
                    data[.eyeLookDownRight] = clamp(-vOffset * gazeSensitivity, 0, 1)
                }
            }
        }

        data[.cheekSquintLeft] = clamp(data[.mouthSmileLeft] * 0.6, 0, 1)
        data[.cheekSquintRight] = clamp(data[.mouthSmileRight] * 0.6, 0, 1)
        data[.noseSneerLeft] = clamp(data[.mouthUpperUpLeft] * 0.4, 0, 1)
        data[.noseSneerRight] = clamp(data[.mouthUpperUpRight] * 0.4, 0, 1)
    }

    struct MouthGeometry {
        let center: CGPoint
        let width: Float
        let height: Float
        let gap: Float
    }

    /// Lip corners define a local horizontal axis. Screen-space height grows with roll even for a closed mouth.
    static func mouthGeometry(outer: [CGPoint], inner: [CGPoint]) -> MouthGeometry? {
        guard outer.count >= 4, inner.count >= 2, let left = outer.min(by: { $0.x < $1.x }),
              let right = outer.max(by: { $0.x < $1.x }) else { return nil }
        let width = hypot(right.x - left.x, right.y - left.y)
        guard width > 0.001 else { return nil }
        let normal = CGPoint(x: (left.y - right.y) / width, y: (right.x - left.x) / width)
        func span(_ points: [CGPoint]) -> Float {
            var low = CGFloat.infinity, high = -CGFloat.infinity
            for point in points {
                let projected = point.x * normal.x + point.y * normal.y
                low = min(low, projected)
                high = max(high, projected)
            }
            return Float(high - low)
        }
        let center = CGPoint(x: (left.x + right.x) / 2, y: averageY(outer))
        return MouthGeometry(center: center, width: Float(width), height: span(outer), gap: span(inner))
    }

    static func eyeAspectRatio(points: [CGPoint]) -> Float {
        guard points.count >= 6 else { return 0.2 }

        let center = CGPoint(
            x: points.map(\.x).reduce(0, +) / CGFloat(points.count),
            y: points.map(\.y).reduce(0, +) / CGFloat(points.count)
        )
        let covariance = points.reduce((xx: CGFloat.zero, yy: CGFloat.zero, xy: CGFloat.zero)) { result, point in
            let x = point.x - center.x
            let y = point.y - center.y
            return (result.xx + x * x, result.yy + y * y, result.xy + x * y)
        }
        let angle = 0.5 * atan2(2 * covariance.xy, covariance.xx - covariance.yy)
        let major = CGPoint(x: cos(angle), y: sin(angle))
        let minor = CGPoint(x: -major.y, y: major.x)
        let majorRange = points.map { ($0.x - center.x) * major.x + ($0.y - center.y) * major.y }
        let minorRange = points.map { ($0.x - center.x) * minor.x + ($0.y - center.y) * minor.y }
        let horizontalDist = (majorRange.max() ?? 0) - (majorRange.min() ?? 0)
        let verticalDist = (minorRange.max() ?? 0) - (minorRange.min() ?? 0)
        guard horizontalDist > 0.001 else { return 0.2 }
        return Float(verticalDist / horizontalDist)
    }

    private static func earToBlinkValue(_ ear: Float, baseline: Float, glassesMode: Bool) -> Float {
        let effectiveBaseline = max(baseline, 0.15)
        let closedThreshold: Float = glassesMode ? 0.08 : 0.14
        let sensitivity: Float = glassesMode ? 0.8 : 1.0
        let ratio = (effectiveBaseline - ear) / (effectiveBaseline - closedThreshold) * sensitivity
        return clamp(ratio, 0, 1)
    }

    private static func averageY(_ points: [CGPoint]) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        return points.map(\.y).reduce(0, +) / CGFloat(points.count)
    }

    private static func clamp(_ value: Float, _ minValue: Float, _ maxValue: Float) -> Float {
        Swift.min(Swift.max(value, minValue), maxValue)
    }
}
