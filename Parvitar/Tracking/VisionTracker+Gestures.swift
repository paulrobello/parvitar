// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd
import Vision

enum VisionTrackerGestureMapping {
    struct HandCandidate {
        var hand: HandData
        var chirality: VNChirality
        var wrist: SIMD2<Float>
    }

    static func makeHandCandidate(from observation: VNHumanHandPoseObservation) -> HandCandidate? {
        var hand = HandData()

        let jointsToExtract: [HandJoint: VNHumanHandPoseObservation.JointName] = [
            .wrist: .wrist,
            .thumbTip: .thumbTip, .thumbIP: .thumbIP, .thumbMP: .thumbMP, .thumbCMC: .thumbCMC,
            .indexTip: .indexTip, .indexDIP: .indexDIP, .indexPIP: .indexPIP, .indexMCP: .indexMCP,
            .middleTip: .middleTip, .middleDIP: .middleDIP, .middlePIP: .middlePIP, .middleMCP: .middleMCP,
            .ringTip: .ringTip, .ringDIP: .ringDIP, .ringPIP: .ringPIP, .ringMCP: .ringMCP,
            .littleTip: .littleTip, .littleDIP: .littleDIP, .littlePIP: .littlePIP, .littleMCP: .littleMCP
        ]

        for (joint, visionName) in jointsToExtract {
            if let point = try? observation.recognizedPoint(visionName), point.confidence > 0.15 {
                hand[joint] = SIMD2<Float>(Float(point.location.x), Float(point.location.y))
                hand.setConfidence(Float(point.confidence), for: joint)
            }
        }

        let wrist = hand[.wrist]
        guard wrist != .zero else { return nil }

        hand.isDetected = true

        var chirality = observation.chirality
        if chirality == .unknown {
            chirality = wrist.x < 0.5 ? .left : .right
        }

        return HandCandidate(hand: hand, chirality: chirality, wrist: wrist)
    }

    static func assignHands(
        from candidates: [HandCandidate],
        previousData: BlendshapeData?,
        into data: inout BlendshapeData
    ) {
        guard !candidates.isEmpty else { return }

        var left: HandCandidate?
        var right: HandCandidate?
        var unresolved: [HandCandidate] = []

        for candidate in candidates {
            switch candidate.chirality {
            case .left where left == nil:
                left = candidate
            case .right where right == nil:
                right = candidate
            default:
                unresolved.append(candidate)
            }
        }

        if !unresolved.isEmpty {
            resolveUncertainHands(
                unresolved,
                previousData: previousData,
                left: &left,
                right: &right
            )
        }

        if let left {
            data.leftHand = left.hand
        }
        if let right {
            data.rightHand = right.hand
        }
    }

    static func updateGestures(_ data: inout BlendshapeData) {
        data.gestures = HandGestureRecognizer.gestures(for: data.leftHand)
            .union(HandGestureRecognizer.gestures(for: data.rightHand))
    }

    private static func resolveUncertainHands(
        _ unresolved: [HandCandidate],
        previousData: BlendshapeData?,
        left: inout HandCandidate?,
        right: inout HandCandidate?
    ) {
        let unresolvedLimited = Array(unresolved.prefix(2))

        let previousLeft = previousData?.leftHand[.wrist]
        let previousRight = previousData?.rightHand[.wrist]
        let hasPrevLeft = previousData?.leftHand.isDetected == true && previousLeft != .zero
        let hasPrevRight = previousData?.rightHand.isDetected == true && previousRight != .zero

        if unresolvedLimited.count == 2, left == nil, right == nil, hasPrevLeft, hasPrevRight,
           let pLeft = previousLeft, let pRight = previousRight {
            let first = unresolvedLimited[0]
            let second = unresolvedLimited[1]
            let costA = simd_length(first.wrist - pLeft) + simd_length(second.wrist - pRight)
            let costB = simd_length(first.wrist - pRight) + simd_length(second.wrist - pLeft)
            if costA <= costB {
                left = first
                right = second
            } else {
                left = second
                right = first
            }
            return
        }

        for candidate in unresolvedLimited {
            if left == nil, right == nil {
                if hasPrevLeft, hasPrevRight, let pLeft = previousLeft, let pRight = previousRight {
                    let leftDist = simd_length(candidate.wrist - pLeft)
                    let rightDist = simd_length(candidate.wrist - pRight)
                    if leftDist <= rightDist {
                        left = candidate
                    } else {
                        right = candidate
                    }
                } else if candidate.wrist.x < 0.5 {
                    left = candidate
                } else {
                    right = candidate
                }
            } else if left == nil {
                left = candidate
            } else if right == nil {
                right = candidate
            }
        }
    }
}
