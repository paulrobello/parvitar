// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import simd
import XCTest

final class HandGestureRecognizerTests: XCTestCase {
    private struct FingerConfig {
        var base: HandJoint
        var pip: HandJoint
        var tip: HandJoint
        var extended: Bool
        var spreadX: Float
    }

    private struct FingerState {
        var index: Bool
        var middle: Bool
        var ring: Bool
        var little: Bool
    }

    private enum ThumbPose {
        case up
        case down
    }

    func testThumbsUpGesture() {
        let hand = makeHand(
            thumbPose: .up,
            thumbExtended: true,
            fingerState: .init(index: false, middle: false, ring: false, little: false)
        )

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertTrue(gestures.contains(.thumbsUp))
        XCTAssertFalse(gestures.contains(.thumbsDown))
        XCTAssertFalse(gestures.contains(.peace))
        XCTAssertFalse(gestures.contains(.point))
    }

    func testThumbsDownGesture() {
        let hand = makeHand(
            thumbPose: .down,
            thumbExtended: true,
            fingerState: .init(index: false, middle: false, ring: false, little: false)
        )

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertTrue(gestures.contains(.thumbsDown))
        XCTAssertFalse(gestures.contains(.thumbsUp))
    }

    func testFoldedThumbDoesNotTriggerThumbsDown() {
        let hand = makeHand(
            thumbPose: .down,
            thumbExtended: false,
            fingerState: .init(index: false, middle: false, ring: false, little: false)
        )

        XCTAssertFalse(HandGestureRecognizer.gestures(for: hand).contains(.thumbsDown))
    }

    func testThumbsUpRequiresLittleFingerFolded() {
        let hand = makeHand(
            thumbPose: .up,
            thumbExtended: true,
            fingerState: .init(index: false, middle: false, ring: false, little: true)
        )

        XCTAssertFalse(HandGestureRecognizer.gestures(for: hand).contains(.thumbsUp))
    }

    func testThumbsDownRequiresLittleFingerFolded() {
        let hand = makeHand(
            thumbPose: .down,
            thumbExtended: true,
            fingerState: .init(index: false, middle: false, ring: false, little: true)
        )

        XCTAssertFalse(HandGestureRecognizer.gestures(for: hand).contains(.thumbsDown))
    }

    func testPeaceGesture() {
        let hand = makeHand(
            thumbPose: .up,
            thumbExtended: false,
            fingerState: .init(index: true, middle: true, ring: false, little: false)
        )

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertTrue(gestures.contains(.peace))
        XCTAssertFalse(gestures.contains(.thumbsUp))
    }

    func testPointGesture() {
        let hand = makeHand(
            thumbPose: .up,
            thumbExtended: false,
            fingerState: .init(index: true, middle: false, ring: false, little: false)
        )

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertTrue(gestures.contains(.point))
    }

    func testOpenPalmGesture() {
        let hand = makeHand(
            thumbPose: .up,
            thumbExtended: true,
            fingerState: .init(index: true, middle: true, ring: true, little: true)
        )

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertTrue(gestures.contains(.openPalm))
    }

    func testHeartGesture() {
        var hand = makeHand(
            thumbPose: .up,
            thumbExtended: true,
            fingerState: .init(index: true, middle: false, ring: false, little: false)
        )
        hand[.thumbTip] = SIMD2<Float>(0.45, 0.62)
        hand[.indexTip] = SIMD2<Float>(0.46, 0.64)
        hand.setConfidence(1.0, for: .thumbTip)
        hand.setConfidence(1.0, for: .indexTip)

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertTrue(gestures.contains(.heart))
    }

    func testLowConfidenceDoesNotTriggerGesture() {
        var hand = makeHand(
            thumbPose: .up,
            thumbExtended: true,
            fingerState: .init(index: false, middle: false, ring: false, little: false)
        )
        hand.setConfidence(0.1, for: .thumbTip)

        let gestures = HandGestureRecognizer.gestures(for: hand)
        XCTAssertFalse(gestures.contains(.thumbsUp))
    }

    func testSparseHandDoesNotTreatMissingFingerAsFolded() {
        var hand = makeHand(
            thumbPose: .up,
            thumbExtended: false,
            fingerState: .init(index: true, middle: false, ring: false, little: false)
        )
        hand[.littlePIP] = .zero
        hand.setConfidence(0.0, for: .littlePIP)

        XCTAssertTrue(HandGestureRecognizer.gestures(for: hand).isEmpty)
    }

    private func makeHand(
        thumbPose: ThumbPose,
        thumbExtended: Bool,
        fingerState: FingerState
    ) -> HandData {
        var hand = HandData()
        hand.isDetected = true
        hand[.wrist] = SIMD2<Float>(0.5, 0.2)
        hand.setConfidence(1.0, for: .wrist)

        configureThumb(hand: &hand, extended: thumbExtended, pose: thumbPose)
        configureFinger(
            hand: &hand,
            config: FingerConfig(
                base: .indexMCP,
                pip: .indexPIP,
                tip: .indexTip,
                extended: fingerState.index,
                spreadX: -0.06
            )
        )
        configureFinger(
            hand: &hand,
            config: FingerConfig(
                base: .middleMCP,
                pip: .middlePIP,
                tip: .middleTip,
                extended: fingerState.middle,
                spreadX: 0.0
            )
        )
        configureFinger(
            hand: &hand,
            config: FingerConfig(
                base: .ringMCP,
                pip: .ringPIP,
                tip: .ringTip,
                extended: fingerState.ring,
                spreadX: 0.06
            )
        )
        configureFinger(
            hand: &hand,
            config: FingerConfig(
                base: .littleMCP,
                pip: .littlePIP,
                tip: .littleTip,
                extended: fingerState.little,
                spreadX: 0.12
            )
        )

        return hand
    }

    private func configureThumb(hand: inout HandData, extended: Bool, pose: ThumbPose) {
        let wrist = hand[.wrist]
        let baseY: Float = 0.31
        let pipY: Float = extended ? 0.45 : 0.30
        let tipY: Float = switch (extended, pose) {
        case (false, _):
            0.28
        case (true, .up):
            0.72
        case (true, .down):
            0.14
        }

        hand[.thumbCMC] = SIMD2<Float>(wrist.x - 0.10, baseY)
        hand[.thumbIP] = SIMD2<Float>(wrist.x - 0.14, pipY)
        hand[.thumbTip] = SIMD2<Float>(wrist.x - 0.16, tipY)

        hand.setConfidence(1.0, for: .thumbCMC)
        hand.setConfidence(1.0, for: .thumbIP)
        hand.setConfidence(1.0, for: .thumbTip)
    }

    private func configureFinger(hand: inout HandData, config: FingerConfig) {
        let wrist = hand[.wrist]
        let baseY: Float = 0.32
        let pipY: Float = config.extended ? 0.48 : 0.30
        let tipY: Float = config.extended ? 0.72 : 0.28

        hand[config.base] = SIMD2<Float>(wrist.x + config.spreadX * 0.6, baseY)
        hand[config.pip] = SIMD2<Float>(wrist.x + config.spreadX * 0.85, pipY)
        hand[config.tip] = SIMD2<Float>(wrist.x + config.spreadX, tipY)

        hand.setConfidence(1.0, for: config.base)
        hand.setConfidence(1.0, for: config.pip)
        hand.setConfidence(1.0, for: config.tip)
    }
}
