// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd

enum VisionTrackerSmoothing {
    // This helper intentionally centralizes several trackers/filters to keep
    // VisionTracker's public behavior unchanged during decomposition.
    // swiftlint:disable function_parameter_count
    static func smoothBlendshapes(
        current: BlendshapeData,
        previous: BlendshapeData,
        blendshapeFilters: [Blendshape: OneEuroFilter1D],
        headRotationFilter: OneEuroFilter3D,
        headTranslationFilter: OneEuroFilter3D,
        faceBoundsCenterFilter: OneEuroFilter2D,
        faceBoundsSizeFilter: OneEuroFilter2D,
        leftHandFilters: [HandJoint: OneEuroFilter2D],
        rightHandFilters: [HandJoint: OneEuroFilter2D],
        leftJointHoldFrames: inout [HandJoint: Int],
        rightJointHoldFrames: inout [HandJoint: Int],
        maxJointHoldFrames: Int,
        faceOverlapExtraHoldFrames: Int,
        strongJointConfidenceThreshold: Float,
        weakJointConfidenceThreshold: Float
    ) -> BlendshapeData {
        var smoothed = current
        let timestamp = current.timestamp

        for blendshape in Blendshape.allCases {
            guard let filter = blendshapeFilters[blendshape] else { continue }
            let filteredValue = filter.filter(current[blendshape], timestamp: timestamp)
            smoothed[blendshape] = abs(filteredValue) < 0.01 ? 0 : filteredValue
        }

        smoothed.headRotation = headRotationFilter.filter(current.headRotation, timestamp: timestamp)
        smoothed.headTranslation = headTranslationFilter.filter(current.headTranslation, timestamp: timestamp)
        smoothed.faceBounds = smoothFaceBounds(
            current: current.faceBounds,
            timestamp: timestamp,
            centerFilter: faceBoundsCenterFilter,
            sizeFilter: faceBoundsSizeFilter
        )

        let faceBoundsForOcclusion = current.isFaceDetected ? current.faceBounds : previous.faceBounds
        smoothed.leftHand = smoothHand(
            current: current.leftHand,
            previous: previous.leftHand,
            filters: leftHandFilters,
            holdFrames: &leftJointHoldFrames,
            faceBounds: faceBoundsForOcclusion,
            timestamp: timestamp,
            maxJointHoldFrames: maxJointHoldFrames,
            faceOverlapExtraHoldFrames: faceOverlapExtraHoldFrames,
            strongJointConfidenceThreshold: strongJointConfidenceThreshold,
            weakJointConfidenceThreshold: weakJointConfidenceThreshold
        )
        smoothed.rightHand = smoothHand(
            current: current.rightHand,
            previous: previous.rightHand,
            filters: rightHandFilters,
            holdFrames: &rightJointHoldFrames,
            faceBounds: faceBoundsForOcclusion,
            timestamp: timestamp,
            maxJointHoldFrames: maxJointHoldFrames,
            faceOverlapExtraHoldFrames: faceOverlapExtraHoldFrames,
            strongJointConfidenceThreshold: strongJointConfidenceThreshold,
            weakJointConfidenceThreshold: weakJointConfidenceThreshold
        )

        return smoothed
    }

    static func smoothFaceBounds(
        current: SIMD4<Float>,
        timestamp: TimeInterval,
        centerFilter: OneEuroFilter2D,
        sizeFilter: OneEuroFilter2D
    ) -> SIMD4<Float> {
        guard current.z > 0.001, current.w > 0.001 else { return current }

        let currentCenter = SIMD2<Float>(
            current.x + current.z * 0.5,
            current.y + current.w * 0.5
        )
        let currentSize = SIMD2<Float>(current.z, current.w)

        let filteredCenter = centerFilter.filter(currentCenter, timestamp: timestamp)
        let filteredSize = sizeFilter.filter(currentSize, timestamp: timestamp)

        let width = max(filteredSize.x, 0.01)
        let height = max(filteredSize.y, 0.01)

        return SIMD4<Float>(
            filteredCenter.x - width * 0.5,
            filteredCenter.y - height * 0.5,
            width,
            height
        )
    }

    static func smoothHand(
        current: HandData,
        previous: HandData,
        filters: [HandJoint: OneEuroFilter2D],
        holdFrames: inout [HandJoint: Int],
        faceBounds: SIMD4<Float>,
        timestamp: TimeInterval,
        maxJointHoldFrames: Int,
        faceOverlapExtraHoldFrames: Int,
        strongJointConfidenceThreshold: Float,
        weakJointConfidenceThreshold: Float
    ) -> HandData {
        if !current.isDetected, !previous.isDetected { return current }

        var smoothed = current.isDetected ? current : previous
        let holdLimit = jointHoldLimit(
            currentHand: current,
            previousHand: previous,
            faceBounds: faceBounds,
            maxJointHoldFrames: maxJointHoldFrames,
            faceOverlapExtraHoldFrames: faceOverlapExtraHoldFrames
        )
        var hasAnyJoint = false

        for joint in HandJoint.allCases {
            let currPos = current[joint]
            let prevPos = previous[joint]
            let confidence = current.confidence(for: joint)

            if currPos != .zero, confidence >= strongJointConfidenceThreshold {
                smoothed[joint] = filters[joint]!.filter(currPos, timestamp: timestamp)
                smoothed.setConfidence(confidence, for: joint)
                holdFrames[joint] = 0
                hasAnyJoint = true
                continue
            }

            if currPos != .zero, confidence >= weakJointConfidenceThreshold {
                let target = prevPos != .zero
                    ? prevPos + (currPos - prevPos) * confidence
                    : currPos
                smoothed[joint] = filters[joint]!.filter(target, timestamp: timestamp)
                smoothed.setConfidence(confidence, for: joint)
                holdFrames[joint] = 0
                hasAnyJoint = true
                continue
            }

            if prevPos != .zero, (holdFrames[joint] ?? 0) < holdLimit {
                holdFrames[joint] = (holdFrames[joint] ?? 0) + 1
                smoothed[joint] = prevPos
                smoothed.setConfidence(previous.confidence(for: joint) * 0.9, for: joint)
                hasAnyJoint = true
                continue
            }

            smoothed[joint] = .zero
            smoothed.setConfidence(0.0, for: joint)
            holdFrames[joint] = 0
        }

        smoothed.isDetected = hasAnyJoint
        return smoothed
    }

    static func applySmoothingParameters(
        smoothingAmount: Float,
        eyeSmoothing: Float,
        mouthSmoothing: Float,
        handSmoothing: Float,
        blendshapeFilters: [Blendshape: OneEuroFilter1D],
        leftHandFilters: [HandJoint: OneEuroFilter2D],
        rightHandFilters: [HandJoint: OneEuroFilter2D],
        headRotationFilter: OneEuroFilter3D,
        headTranslationFilter: OneEuroFilter3D
    ) {
        func clamp01(_ value: Float) -> Float {
            clamp(value, 0.1, 0.9)
        }

        func smoothingToCutoff(_ value: Float, low: Float, high: Float) -> Float {
            let t = (clamp01(value) - 0.1) / 0.8
            return high - t * (high - low)
        }

        let otherCutoff = smoothingToCutoff(smoothingAmount, low: 0.35, high: 4.2)
        let eyeCutoff = smoothingToCutoff(eyeSmoothing, low: 0.25, high: 5.0)
        let mouthCutoff = smoothingToCutoff(mouthSmoothing, low: 0.35, high: 8.5)
        let handCutoff = smoothingToCutoff(handSmoothing, low: 0.25, high: 6.0)

        for blendshape in Blendshape.allCases {
            guard let filter = blendshapeFilters[blendshape] else { continue }
            switch blendshape.smoothingRegion {
            case .eye:
                filter.minCutoff = eyeCutoff
                filter.beta = max(0.001, 0.012 * (1.0 - clamp01(eyeSmoothing)))
            case .mouth:
                filter.minCutoff = mouthCutoff
                filter.beta = max(0.01, 0.09 * (1.0 - clamp01(mouthSmoothing)))
            case .other:
                filter.minCutoff = otherCutoff
                filter.beta = max(0.005, 0.03 * (1.0 - clamp01(smoothingAmount)))
            }
        }

        for joint in HandJoint.allCases {
            leftHandFilters[joint]?.minCutoff = handCutoff
            rightHandFilters[joint]?.minCutoff = handCutoff
            let handBeta = max(0.01, 0.07 * (1.0 - clamp01(handSmoothing)))
            leftHandFilters[joint]?.beta = handBeta
            rightHandFilters[joint]?.beta = handBeta
        }

        let headCutoff = smoothingToCutoff(smoothingAmount, low: 0.25, high: 3.2)
        headRotationFilter.minCutoff = headCutoff
        headRotationFilter.beta = max(0.003, 0.02 * (1.0 - clamp01(smoothingAmount)))
        headTranslationFilter.minCutoff = headCutoff
        headTranslationFilter.beta = max(0.005, 0.03 * (1.0 - clamp01(smoothingAmount)))
    }

    // swiftlint:enable function_parameter_count

    static func clearHandHoldFrames(
        leftJointHoldFrames: inout [HandJoint: Int],
        rightJointHoldFrames: inout [HandJoint: Int]
    ) {
        for joint in HandJoint.allCases {
            leftJointHoldFrames[joint] = 0
            rightJointHoldFrames[joint] = 0
        }
    }

    private static func jointHoldLimit(
        currentHand: HandData,
        previousHand: HandData,
        faceBounds: SIMD4<Float>,
        maxJointHoldFrames: Int,
        faceOverlapExtraHoldFrames: Int
    ) -> Int {
        if isHandNearFace(currentHand, faceBounds: faceBounds) || isHandNearFace(previousHand, faceBounds: faceBounds) {
            return maxJointHoldFrames + faceOverlapExtraHoldFrames
        }
        return maxJointHoldFrames
    }

    private static func isHandNearFace(_ hand: HandData, faceBounds: SIMD4<Float>) -> Bool {
        guard faceBounds.z > 0.001, faceBounds.w > 0.001 else { return false }

        let marginX = faceBounds.z * 0.40
        let marginY = faceBounds.w * 0.45
        let minX = faceBounds.x - marginX
        let maxX = faceBounds.x + faceBounds.z + marginX
        let minY = faceBounds.y - marginY
        let maxY = faceBounds.y + faceBounds.w + marginY

        let anchors: [HandJoint] = [.wrist, .indexMCP, .indexTip, .thumbTip]
        for joint in anchors {
            let point = hand[joint]
            if point == .zero { continue }
            if point.x >= minX, point.x <= maxX, point.y >= minY, point.y <= maxY {
                return true
            }
        }

        return false
    }

    private static func clamp(_ value: Float, _ minValue: Float, _ maxValue: Float) -> Float {
        Swift.min(Swift.max(value, minValue), maxValue)
    }
}
