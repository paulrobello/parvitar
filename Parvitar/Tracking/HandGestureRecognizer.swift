// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd

/// Utility for recognizing coarse hand gestures from tracked hand joints.
enum HandGestureRecognizer {
    /// Returns all gestures recognized from the given hand data.
    static func gestures(for hand: HandData) -> Set<HandGesture> {
        guard hasCompleteGesturePose(hand) else { return [] }

        let states = fingerStates(for: hand)
        var gestures: Set<HandGesture> = []

        let thumbExtended = states[.thumb] ?? false
        let indexExtended = states[.index] ?? false
        let middleExtended = states[.middle] ?? false
        let ringExtended = states[.ring] ?? false
        let littleExtended = states[.little] ?? false
        let thumbDirection = thumbDirection(for: hand)
        // A downward thumb can be nearer the wrist than its interphalangeal joint.
        let thumbSpan = simd_distance(hand[.thumbTip], hand[.thumbCMC])
        let palmSpan = simd_distance(hand[.middleMCP], hand[.wrist])
        // Thumbs-up: thumb extended upward, most other fingers folded.
        if thumbExtended, thumbDirection == .up, !indexExtended, !middleExtended, !ringExtended, !littleExtended {
            gestures.insert(.thumbsUp)
        }

        // Thumbs-down: thumb extended downward, most other fingers folded.
        if thumbSpan > palmSpan * 0.8, thumbDirection == .down, !indexExtended, !middleExtended, !ringExtended, !littleExtended {
            gestures.insert(.thumbsDown)
        }

        // Peace sign: index + middle extended, others folded.
        if indexExtended, middleExtended, !ringExtended, !littleExtended {
            gestures.insert(.peace)
        }

        // Finger-heart: thumb/index pinch with remaining fingers folded.
        if isHeartGesture(
            hand: hand,
            middleExtended: middleExtended,
            ringExtended: ringExtended,
            littleExtended: littleExtended
        ) {
            gestures.insert(.heart)
        }

        // Pointing: only index extended.
        if indexExtended, !middleExtended, !ringExtended, !littleExtended, !gestures.contains(.heart) {
            gestures.insert(.point)
        }

        // Open palm: all fingers extended.
        if thumbExtended, indexExtended, middleExtended, ringExtended, littleExtended {
            gestures.insert(.openPalm)
        }

        return gestures
    }

    private static let required: [HandJoint] = [
        .wrist, .thumbTip, .thumbIP, .thumbCMC,
        .indexTip, .indexPIP, .indexMCP,
        .middleTip, .middlePIP, .middleMCP,
        .ringTip, .ringPIP, .ringMCP,
        .littleTip, .littlePIP, .littleMCP
    ]
    private static func hasCompleteGesturePose(_ hand: HandData) -> Bool {
        hand.isDetected && required.allSatisfy { joint in
            hand[joint] != .zero && hand.confidence(for: joint) >= 0.25
        }
    }

    // MARK: - Finger State

    private enum Finger {
        case thumb
        case index
        case middle
        case ring
        case little
    }

    private enum ThumbDirection {
        case up
        case down
        case neutral
    }

    private static func fingerStates(for hand: HandData) -> [Finger: Bool] {
        let wrist = hand[.wrist]
        guard wrist != .zero else { return [:] }

        return [
            .thumb: isExtended(
                hand: hand,
                tip: .thumbTip,
                pip: .thumbIP,
                base: .thumbCMC
            ),
            .index: isExtended(
                hand: hand,
                tip: .indexTip,
                pip: .indexPIP,
                base: .indexMCP
            ),
            .middle: isExtended(
                hand: hand,
                tip: .middleTip,
                pip: .middlePIP,
                base: .middleMCP
            ),
            .ring: isExtended(
                hand: hand,
                tip: .ringTip,
                pip: .ringPIP,
                base: .ringMCP
            ),
            .little: isExtended(
                hand: hand,
                tip: .littleTip,
                pip: .littlePIP,
                base: .littleMCP
            )
        ]
    }

    /// A finger is considered extended when:
    /// 1) tip is farther from wrist than PIP and base, and
    /// 2) tip confidence is reasonably high.
    private static func isExtended(
        hand: HandData,
        tip: HandJoint,
        pip: HandJoint,
        base: HandJoint
    ) -> Bool {
        let wrist = hand[.wrist]
        let tipPoint = hand[tip]
        let pipPoint = hand[pip]
        let basePoint = hand[base]

        guard wrist != .zero, tipPoint != .zero, pipPoint != .zero, basePoint != .zero, hand.confidence(for: tip) >= 0.25 else { return false }

        let tipDist = simd_length(tipPoint - wrist)
        let pipDist = simd_length(pipPoint - wrist)
        let baseDist = simd_length(basePoint - wrist)

        return tipDist > pipDist * 1.06 && tipDist > baseDist * 1.18
    }

    private static func thumbDirection(for hand: HandData) -> ThumbDirection {
        let tip = hand[.thumbTip]
        let base = hand[.thumbCMC]

        guard tip != .zero, base != .zero, hand.confidence(for: .thumbTip) >= 0.25 else { return .neutral }

        let deltaY = tip.y - base.y
        if deltaY > 0.04 { return .up }
        if deltaY < -0.04 { return .down }
        return .neutral
    }

    private static func isHeartGesture(
        hand: HandData,
        middleExtended: Bool,
        ringExtended: Bool,
        littleExtended: Bool
    ) -> Bool {
        guard !middleExtended, !ringExtended, !littleExtended else { return false }

        let wrist = hand[.wrist]
        let thumbTip = hand[.thumbTip]
        let indexTip = hand[.indexTip]
        let indexBase = hand[.indexMCP]
        let middleBase = hand[.middleMCP]
        let thumbBase = hand[.thumbCMC]

        guard wrist != .zero,
              thumbTip != .zero,
              indexTip != .zero,
              indexBase != .zero,
              middleBase != .zero,
              thumbBase != .zero,
              hand.confidence(for: .thumbTip) >= 0.25, hand.confidence(for: .indexTip) >= 0.25 else { return false }

        // Use palm size to normalize pinch distance across near/far hands.
        let palmScale = max(
            0.06,
            simd_length(indexBase - wrist),
            simd_length(middleBase - wrist)
        )
        let pinchDistance = simd_length(thumbTip - indexTip)
        let pinchCloseEnough = pinchDistance < palmScale * 0.55

        // Keep pinch near the top of the hand to avoid classifying a closed fist as a heart.
        let pinchHeight = (thumbTip.y + indexTip.y) * 0.5
        let knuckleHeight = max(indexBase.y, thumbBase.y)
        let aboveKnuckles = pinchHeight > knuckleHeight + 0.02

        return pinchCloseEnough && aboveKnuckles
    }
}
