// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import simd

enum ProceduralAvatarHands {
    static func calibrationReferenceWrist(from data: BlendshapeData) -> SIMD2<Float>? {
        let left = data.leftHand
        let right = data.rightHand

        let leftWrist = left[.wrist]
        let rightWrist = right[.wrist]
        let leftValid = left.isDetected && leftWrist != .zero
        let rightValid = right.isDetected && rightWrist != .zero

        if leftValid, !rightValid { return leftWrist }
        if rightValid, !leftValid { return rightWrist }
        if !leftValid, !rightValid { return nil }

        let bounds = data.faceBounds
        let faceCenter = SIMD2<Float>(
            bounds.x + bounds.z * 0.5,
            bounds.y + bounds.w * 0.5
        )
        let leftDistance = simd_length(leftWrist - faceCenter)
        let rightDistance = simd_length(rightWrist - faceCenter)
        return leftDistance < rightDistance ? leftWrist : rightWrist
    }

    /// Robust sample aggregation: drop farthest quartile from the median center.
    static func robustAveragePoint(_ points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        if points.count == 1 { return points[0] }

        let sortedX = points.map(\.x).sorted()
        let sortedY = points.map(\.y).sorted()
        let median = CGPoint(
            x: sortedX[sortedX.count / 2],
            y: sortedY[sortedY.count / 2]
        )

        let ranked = points.map { point in
            let dx = point.x - median.x
            let dy = point.y - median.y
            let dist = sqrt(dx * dx + dy * dy)
            return (point, dist)
        }
        .sorted { $0.1 < $1.1 }

        let keepCount = max(1, Int(CGFloat(ranked.count) * 0.75))
        let kept = ranked.prefix(keepCount).map(\.0)

        let sx = kept.reduce(CGFloat(0)) { $0 + $1.x }
        let sy = kept.reduce(CGFloat(0)) { $0 + $1.y }
        let c = CGFloat(kept.count)
        return CGPoint(x: sx / c, y: sy / c)
    }

    static func targetCalibrationPosition(
        for point: ProceduralHandCalibrationPoint,
        radius: CGFloat
    ) -> CGPoint {
        let horizontalRadius = radius * 1.2
        return switch point {
        case .top:
            CGPoint(x: 0, y: radius)
        case .left:
            CGPoint(x: -horizontalRadius, y: 0)
        case .right:
            CGPoint(x: horizontalRadius, y: 0)
        case .chin:
            CGPoint(x: 0, y: -radius)
        }
    }
}

@MainActor
extension ProceduralAvatarRenderer {
    func mapVisionPointToAvatarSpace(
        _ point: SIMD2<Float>,
        size: CGSize,
        faceBounds: SIMD4<Float>? = nil,
        applyCalibration: Bool = true
    ) -> CGPoint? {
        let visionX = CGFloat(point.x)
        let visionY = CGFloat(point.y)
        guard visionX > 0.01, visionX < 0.99, visionY > 0.01, visionY < 0.99 else { return nil }

        let bounds = faceBounds ?? currentData.faceBounds
        let hasFaceBounds = bounds.z > 0.01 && bounds.w > 0.01
        guard hasFaceBounds, currentFaceRadius > 0 else {
            return CGPoint(
                x: (visionX - 0.5) * size.width,
                y: (visionY - 0.5) * size.height
            )
        }

        let faceCenterX = CGFloat(bounds.x + bounds.z * 0.5)
        // Vision face bounds track the facial area, not the full skull.
        // Shift the mapping center slightly upward to better align head-top interactions.
        let headCenterYOffset = CGFloat(bounds.w) * 0.06
        let faceCenterY = CGFloat(bounds.y + bounds.w * 0.5) + headCenterYOffset

        // Vision face bounds are in image-normalized space, so scale hand deltas by
        // the ratio between rendered head size and detected face size.
        // Inflate observed dimensions slightly to approximate skull size (face box is tighter).
        let observedFaceWidth = CGFloat(bounds.z) * size.width
        let observedFaceHeight = CGFloat(bounds.w) * size.height
        let estimatedHeadWidth = observedFaceWidth * 1.12
        let estimatedHeadHeight = observedFaceHeight * 1.25
        let observedFaceDiameter = max(estimatedHeadWidth, estimatedHeadHeight)
        let renderedFaceDiameter = currentFaceRadius * 2.0
        let rawHandScale = renderedFaceDiameter / max(observedFaceDiameter, 1.0)
        let handScale = max(0.6, min(2.2, rawHandScale))
        let handScaleY = handScale * 0.9

        let mapped = CGPoint(
            x: (visionX - faceCenterX) * size.width * handScale,
            y: (visionY - faceCenterY) * size.height * handScaleY
        )

        guard applyCalibration else { return mapped }
        return CGPoint(
            x: mapped.x * handCalibration.scaleX + currentFaceRadius * handCalibration.offsetX,
            y: mapped.y * handCalibration.scaleY + currentFaceRadius * handCalibration.offsetY
        )
    }

    func calculateWristPos(hand: HandData, size: CGSize) -> CGPoint? {
        guard hand.isDetected else { return nil }
        return mapVisionPointToAvatarSpace(hand[.wrist], size: size)
    }

    func storeCalibrationSample(from data: BlendshapeData) {
        let bounds = data.faceBounds
        guard data.isFaceDetected, bounds.z > 0.01, bounds.w > 0.01,
              let wrist = ProceduralAvatarHands.calibrationReferenceWrist(from: data) else {
            recentWristSamples.removeAll(keepingCapacity: true)
            return
        }

        recentWristSamples.append(
            WristCalibrationSample(
                wrist: wrist,
                faceBounds: bounds
            )
        )
        if recentWristSamples.count > 32 {
            recentWristSamples.removeFirst(recentWristSamples.count - 32)
        }
    }

    func recomputeHandCalibration() {
        let radius = max(currentFaceRadius, 1.0)
        var calibration = handCalibration

        let left = handCalibrationSamples[.left]
        let right = handCalibrationSamples[.right]
        if let left, let right {
            // Preserve the labels. Mirrored camera coordinates legitimately put the
            // captured left point to the right of the captured right point.
            let dxRaw = right.x - left.x
            if abs(dxRaw) > 0.001 {
                let targetLeft = ProceduralAvatarHands.targetCalibrationPosition(for: .left, radius: radius).x
                let targetRight = ProceduralAvatarHands.targetCalibrationPosition(for: .right, radius: radius).x
                calibration.scaleX = (targetRight - targetLeft) / dxRaw
                let leftOffset = (targetLeft - left.x * calibration.scaleX) / radius
                let rightOffset = (targetRight - right.x * calibration.scaleX) / radius
                calibration.offsetX = (leftOffset + rightOffset) / 2.0
            }
        } else if let left {
            let targetLeft = ProceduralAvatarHands.targetCalibrationPosition(for: .left, radius: radius).x
            calibration.offsetX = (targetLeft - left.x * calibration.scaleX) / radius
        } else if let right {
            let targetRight = ProceduralAvatarHands.targetCalibrationPosition(for: .right, radius: radius).x
            calibration.offsetX = (targetRight - right.x * calibration.scaleX) / radius
        }

        let top = handCalibrationSamples[.top]
        let chin = handCalibrationSamples[.chin]
        if let top, let chin {
            let dyRaw = top.y - chin.y
            if abs(dyRaw) > 0.001 {
                let targetTop = ProceduralAvatarHands.targetCalibrationPosition(for: .top, radius: radius).y
                let targetChin = ProceduralAvatarHands.targetCalibrationPosition(for: .chin, radius: radius).y
                calibration.scaleY = (targetTop - targetChin) / dyRaw
                let topOffset = (targetTop - top.y * calibration.scaleY) / radius
                let chinOffset = (targetChin - chin.y * calibration.scaleY) / radius
                calibration.offsetY = (topOffset + chinOffset) / 2.0
            }
        } else if let top {
            let targetTop = ProceduralAvatarHands.targetCalibrationPosition(for: .top, radius: radius).y
            calibration.offsetY = (targetTop - top.y * calibration.scaleY) / radius
        } else if let chin {
            let targetChin = ProceduralAvatarHands.targetCalibrationPosition(for: .chin, radius: radius).y
            calibration.offsetY = (targetChin - chin.y * calibration.scaleY) / radius
        }

        let scaleXSign: CGFloat = calibration.scaleX < 0 ? -1.0 : 1.0
        calibration.scaleX = scaleXSign * max(0.35, min(4.0, abs(calibration.scaleX)))
        calibration.scaleY = max(0.35, min(2.2, calibration.scaleY))
        calibration.offsetX = max(-1.5, min(1.5, calibration.offsetX))
        calibration.offsetY = max(-1.5, min(1.5, calibration.offsetY))

        handCalibration = calibration
    }
}
