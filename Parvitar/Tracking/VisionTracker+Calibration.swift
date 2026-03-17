// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import Vision

enum VisionTrackerCalibrationMapping {
    struct State {
        var calibration: FaceCalibration
        var calibrationFrameCount: Int
    }

    struct UpdateResult {
        var completedFrame: Bool
    }

    static func updateCalibration(
        landmarks: VNFaceLandmarks2D,
        observation: VNFaceObservation,
        frameTarget: Int,
        state: inout State
    ) -> UpdateResult {
        guard state.calibrationFrameCount < frameTarget else {
            return UpdateResult(completedFrame: false)
        }
        state.calibrationFrameCount += 1
        let weight = 1.0 / Float(state.calibrationFrameCount)

        var calibration = state.calibration

        if let leftEye = landmarks.leftEye {
            let ear = eyeAspectRatio(points: leftEye.normalizedPoints)
            calibration.leftEyeOpenEAR += (ear - calibration.leftEyeOpenEAR) * weight
        }

        if let rightEye = landmarks.rightEye {
            let ear = eyeAspectRatio(points: rightEye.normalizedPoints)
            calibration.rightEyeOpenEAR += (ear - calibration.rightEyeOpenEAR) * weight
        }

        if let leftBrow = landmarks.leftEyebrow, let leftEye = landmarks.leftEye {
            let dist = Float(averageY(leftBrow.normalizedPoints) - averageY(leftEye.normalizedPoints))
            calibration.leftBrowBaseline += (dist - calibration.leftBrowBaseline) * weight
        }

        if let rightBrow = landmarks.rightEyebrow, let rightEye = landmarks.rightEye {
            let dist = Float(averageY(rightBrow.normalizedPoints) - averageY(rightEye.normalizedPoints))
            calibration.rightBrowBaseline += (dist - calibration.rightBrowBaseline) * weight
        }

        if let leftBrow = landmarks.leftEyebrow, let rightBrow = landmarks.rightEyebrow,
           let leftEye = landmarks.leftEye, let rightEye = landmarks.rightEye {
            let leftInner = leftBrow.normalizedPoints.last.map { Float($0.y) } ?? 0
            let rightInner = rightBrow.normalizedPoints.last.map { Float($0.y) } ?? 0
            let eyeCenter = Float(averageY(leftEye.normalizedPoints) + averageY(rightEye.normalizedPoints)) / 2
            let innerDist = (leftInner + rightInner) / 2 - eyeCenter
            calibration.innerBrowBaseline += (innerDist - calibration.innerBrowBaseline) * weight
        }

        if let outerLips = landmarks.outerLips, let innerLips = landmarks.innerLips {
            let outerPts = outerLips.normalizedPoints
            let innerPts = innerLips.normalizedPoints

            let mouthH = Float((outerPts.map(\.y).max() ?? 0) - (outerPts.map(\.y).min() ?? 0))
            let mouthW = Float((outerPts.map(\.x).max() ?? 0) - (outerPts.map(\.x).min() ?? 0))
            let innerGap = Float((innerPts.map(\.y).max() ?? 0) - (innerPts.map(\.y).min() ?? 0))

            if mouthH > 0.001 {
                calibration.mouthNeutralRatio += (mouthW / mouthH - calibration.mouthNeutralRatio) * weight
            }
            calibration.mouthNeutralWidth += (mouthW - calibration.mouthNeutralWidth) * weight
            calibration.mouthClosedGap += (innerGap - calibration.mouthClosedGap) * weight

            let upperLipY = Float(outerPts.map(\.y).max() ?? 0)
            let lowerLipY = Float(outerPts.map(\.y).min() ?? 0)
            calibration.upperLipBaseline += (upperLipY - calibration.upperLipBaseline) * weight
            calibration.lowerLipBaseline += (lowerLipY - calibration.lowerLipBaseline) * weight
        }

        if let nose = landmarks.nose, let leftEye = landmarks.leftEye, let rightEye = landmarks.rightEye {
            let noseTipY = nose.normalizedPoints.map(\.y).min() ?? 0
            let eyeMidY = (averageY(leftEye.normalizedPoints) + averageY(rightEye.normalizedPoints)) / 2
            let ratio = Float(eyeMidY - noseTipY)
            calibration.noseToEyeBaseline += (ratio - calibration.noseToEyeBaseline) * weight

            let noseCenterX = Float(averageX(nose.normalizedPoints))
            let eyeCenterX = (Float(averageX(leftEye.normalizedPoints)) + Float(averageX(rightEye.normalizedPoints))) / 2
            let xOffset = noseCenterX - eyeCenterX
            calibration.noseXOffsetBaseline += (xOffset - calibration.noseXOffsetBaseline) * weight
        }

        if let leftPupil = landmarks.leftPupil, let leftEye = landmarks.leftEye {
            let pupilPt = leftPupil.normalizedPoints.first
            let eyePts = leftEye.normalizedPoints
            if let pupil = pupilPt, eyePts.count >= 4 {
                let eyeCenterX = eyePts.map(\.x).reduce(0, +) / CGFloat(eyePts.count)
                let eyeCenterY = eyePts.map(\.y).reduce(0, +) / CGFloat(eyePts.count)
                let eyeWidth = (eyePts.map(\.x).max() ?? 0) - (eyePts.map(\.x).min() ?? 0)
                let eyeHeight = (eyePts.map(\.y).max() ?? 0) - (eyePts.map(\.y).min() ?? 0)
                if eyeWidth > 0.001, eyeHeight > 0.001 {
                    let hOffset = Float((pupil.x - eyeCenterX) / eyeWidth)
                    let vOffset = Float((pupil.y - eyeCenterY) / eyeHeight)
                    calibration.leftGazeOffset.x += (hOffset - calibration.leftGazeOffset.x) * weight
                    calibration.leftGazeOffset.y += (vOffset - calibration.leftGazeOffset.y) * weight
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
                    let hOffset = Float((pupil.x - eyeCenterX) / eyeWidth)
                    let vOffset = Float((pupil.y - eyeCenterY) / eyeHeight)
                    calibration.rightGazeOffset.x += (hOffset - calibration.rightGazeOffset.x) * weight
                    calibration.rightGazeOffset.y += (vOffset - calibration.rightGazeOffset.y) * weight
                }
            }
        }

        calibration.neutralFaceWidth += (Float(observation.boundingBox.width) - calibration.neutralFaceWidth) * weight
        calibration.neutralFaceHeight += (Float(observation.boundingBox.height) - calibration.neutralFaceHeight) * weight

        state.calibration = calibration
        return UpdateResult(completedFrame: state.calibrationFrameCount == frameTarget)
    }

    private static func eyeAspectRatio(points: [CGPoint]) -> Float {
        guard points.count >= 6 else { return 0.2 }

        let minX = points.map(\.x).min() ?? 0
        let maxX = points.map(\.x).max() ?? 0
        let horizontalDist = Float(maxX - minX)
        guard horizontalDist > 0.001 else { return 0.2 }

        let meanY = points.map(\.y).reduce(0, +) / CGFloat(points.count)
        let upperPts = points.filter { $0.y >= meanY }
        let lowerPts = points.filter { $0.y < meanY }

        guard !upperPts.isEmpty, !lowerPts.isEmpty else { return 0.2 }

        let upperAvgY = Float(upperPts.map(\.y).reduce(0, +) / CGFloat(upperPts.count))
        let lowerAvgY = Float(lowerPts.map(\.y).reduce(0, +) / CGFloat(lowerPts.count))
        let verticalDist = upperAvgY - lowerAvgY
        return verticalDist / horizontalDist
    }

    private static func averageX(_ points: [CGPoint]) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        return points.map(\.x).reduce(0, +) / CGFloat(points.count)
    }

    private static func averageY(_ points: [CGPoint]) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        return points.map(\.y).reduce(0, +) / CGFloat(points.count)
    }
}
