// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd
import Vision

enum VisionTrackerGestureMapping {
    private static let jointsToExtract: [HandJoint: VNHumanHandPoseObservation.JointName] = [
        .wrist: .wrist,
        .thumbTip: .thumbTip, .thumbIP: .thumbIP, .thumbMP: .thumbMP, .thumbCMC: .thumbCMC,
        .indexTip: .indexTip, .indexDIP: .indexDIP, .indexPIP: .indexPIP, .indexMCP: .indexMCP,
        .middleTip: .middleTip, .middleDIP: .middleDIP, .middlePIP: .middlePIP, .middleMCP: .middleMCP,
        .ringTip: .ringTip, .ringDIP: .ringDIP, .ringPIP: .ringPIP, .ringMCP: .ringMCP,
        .littleTip: .littleTip, .littleDIP: .littleDIP, .littlePIP: .littlePIP, .littleMCP: .littleMCP
    ]

    struct HandCandidate {
        var hand: HandData
        var chirality: VNChirality
        var wrist: SIMD2<Float>
    }

    static func makeHandCandidate(from observation: VNHumanHandPoseObservation) -> HandCandidate? {
        var hand = HandData()

        for (joint, visionName) in jointsToExtract {
            if let point = try? observation.recognizedPoint(visionName), point.confidence > 0.15 {
                hand[joint] = SIMD2<Float>(Float(point.location.x), Float(point.location.y))
                hand.setConfidence(Float(point.confidence), for: joint)
            }
        }

        let wrist = hand[.wrist]
        guard wrist != .zero else { return nil }

        hand.isDetected = true

        return HandCandidate(hand: hand, chirality: observation.chirality, wrist: wrist)
    }

    static func assignHands(
        from candidates: [HandCandidate],
        previousData: BlendshapeData?,
        into data: inout BlendshapeData
    ) {
        guard let first = candidates.first else { return }
        let previousLeft = previousData?.leftHand
        let previousRight = previousData?.rightHand
        let left = previousLeft?.isDetected == true ? previousLeft?[.wrist] : nil
        let right = previousRight?.isDetected == true ? previousRight?[.wrist] : nil
        let second = candidates.dropFirst().first

        // Vision returns at most two hands. Duplicate or unknown labels need a motion-based assignment.
        let firstIsLeft: Bool
        if first.chirality != .unknown, first.chirality != second?.chirality {
            firstIsLeft = first.chirality == .left
        } else if let second, second.chirality != .unknown, first.chirality == .unknown {
            firstIsLeft = second.chirality == .right
        } else if let second {
            func cost(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
                (left.map { simd_distance(a, $0) } ?? 0) + (right.map { simd_distance(b, $0) } ?? 0)
            }
            let direct = cost(first.wrist, second.wrist)
            let swapped = cost(second.wrist, first.wrist)
            firstIsLeft = direct == swapped ? first.wrist.x > second.wrist.x : direct < swapped
        } else if let left, let right {
            firstIsLeft = simd_distance(first.wrist, left) <= simd_distance(first.wrist, right)
        } else if let left, simd_distance(first.wrist, left) < 0.25 {
            firstIsLeft = true
        } else if let right, simd_distance(first.wrist, right) < 0.25 {
            firstIsLeft = false
        } else {
            // In unmirrored capture a person facing the camera has their left hand on image right.
            firstIsLeft = first.wrist.x > 0.5
        }

        data.leftHand = firstIsLeft ? first.hand : (second?.hand ?? HandData())
        data.rightHand = firstIsLeft ? (second?.hand ?? HandData()) : first.hand
    }

    static func updateGestures(_ data: inout BlendshapeData) {
        data.leftHand.gestures = HandGestureRecognizer.gestures(for: data.leftHand)
        data.rightHand.gestures = HandGestureRecognizer.gestures(for: data.rightHand)
        data.gestures = data.leftHand.gestures.union(data.rightHand.gestures)
    }
}
