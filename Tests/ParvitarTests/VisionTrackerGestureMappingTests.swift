// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import simd
import Vision
import XCTest

final class VisionTrackerGestureMappingTests: XCTestCase {
    func testUnknownSingleHandUsesNearestExistingIdentity() {
        var previous = BlendshapeData.empty
        previous.leftHand = makeHand(at: SIMD2<Float>(0.25, 0.5))

        var data = BlendshapeData.empty
        let candidate = makeCandidate(at: SIMD2<Float>(0.27, 0.5), chirality: .unknown)
        VisionTrackerGestureMapping.assignHands(from: [candidate], previousData: previous, into: &data)

        XCTAssertEqual(data.leftHand[.wrist], candidate.wrist)
        XCTAssertFalse(data.rightHand.isDetected)
    }

    func testUnknownHandsStartOnAnatomicalSidesWithoutHistory() {
        let a = makeCandidate(at: SIMD2(0.2, 0.5), chirality: .unknown)
        let b = makeCandidate(at: SIMD2(0.7, 0.5), chirality: .unknown)
        var data = BlendshapeData.empty
        VisionTrackerGestureMapping.assignHands(from: [a, b], previousData: nil, into: &data)
        XCTAssertEqual(data.leftHand[.wrist], b.wrist)
        XCTAssertEqual(data.rightHand[.wrist], a.wrist)
    }

    func testDuplicateChiralityUsesNearestPriorHandsInsteadOfObservationOrder() {
        var previous = BlendshapeData.empty
        previous.leftHand = makeHand(at: SIMD2<Float>(0.2, 0.5))
        previous.rightHand = makeHand(at: SIMD2<Float>(0.8, 0.5))

        let nearRight = makeCandidate(at: SIMD2<Float>(0.79, 0.5), chirality: .left)
        let nearLeft = makeCandidate(at: SIMD2<Float>(0.21, 0.5), chirality: .left)
        var data = BlendshapeData.empty
        VisionTrackerGestureMapping.assignHands(
            from: [nearRight, nearLeft], previousData: previous, into: &data
        )

        XCTAssertEqual(data.leftHand[.wrist], nearLeft.wrist)
        XCTAssertEqual(data.rightHand[.wrist], nearRight.wrist)
    }

    private func makeCandidate(at wrist: SIMD2<Float>, chirality: VNChirality) -> VisionTrackerGestureMapping.HandCandidate {
        VisionTrackerGestureMapping.HandCandidate(
            hand: makeHand(at: wrist), chirality: chirality, wrist: wrist
        )
    }

    private func makeHand(at wrist: SIMD2<Float>) -> HandData {
        var hand = HandData()
        hand.isDetected = true
        hand[.wrist] = wrist
        hand.setConfidence(1.0, for: .wrist)
        return hand
    }
}
