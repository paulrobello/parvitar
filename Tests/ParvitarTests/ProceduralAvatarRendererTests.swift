// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class ProceduralAvatarRendererTests: XCTestCase {
    @MainActor
    func testHandCalibrationPreservesMirroredLeftRightOrdering() {
        let renderer = ProceduralAvatarRenderer(width: 640, height: 480)
        renderer.currentFaceRadius = 100
        renderer.handCalibrationSamples[.left] = CGPoint(x: 120, y: 0)
        renderer.handCalibrationSamples[.right] = CGPoint(x: -120, y: 0)

        renderer.recomputeHandCalibration()

        XCTAssertEqual(renderer.handCalibration.scaleX, -1, accuracy: 0.001)
        XCTAssertEqual(renderer.handCalibration.offsetX, 0, accuracy: 0.001)
    }

    @MainActor
    func testCalibrationRejectsWristAfterTrackingLoss() {
        let renderer = ProceduralAvatarRenderer(width: 640, height: 480)
        renderer.currentFaceRadius = 100
        var frame = BlendshapeData.empty
        frame.isFaceDetected = true
        frame.faceBounds = SIMD4(0.3, 0.3, 0.4, 0.4)
        frame.leftHand.isDetected = true
        frame.leftHand[.wrist] = SIMD2(0.3, 0.5)
        renderer.updateBlendshapes(frame)
        XCTAssertTrue(renderer.captureHandCalibrationPoint(.left))
        frame.leftHand = HandData()
        renderer.updateBlendshapes(frame)
        XCTAssertFalse(renderer.captureHandCalibrationPoint(.right))
    }

    func testEyeOpennessFromBlinkClampsToUnitInterval() {
        XCTAssertEqual(ProceduralAvatarRenderer.eyeOpenness(fromBlink: -0.25), 1.0, accuracy: 0.0001)
        XCTAssertEqual(ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.0), 1.0, accuracy: 0.0001)
        XCTAssertEqual(ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(ProceduralAvatarRenderer.eyeOpenness(fromBlink: 1.0), 0.0, accuracy: 0.0001)
        XCTAssertEqual(ProceduralAvatarRenderer.eyeOpenness(fromBlink: 1.4), 0.0, accuracy: 0.0001)
    }

    func testEyeOpennessFromBlinkIsMonotonic() {
        let open = ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.1)
        let half = ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.5)
        let closed = ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.9)

        XCTAssertGreaterThan(open, half)
        XCTAssertGreaterThan(half, closed)
    }

    func testEyeOpennessFromBlinkSupportsLegacyBinaryMode() {
        XCTAssertEqual(
            ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.2, useBinaryEyeState: true),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.5, useBinaryEyeState: true),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.5001, useBinaryEyeState: true),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ProceduralAvatarRenderer.eyeOpenness(fromBlink: 0.9, useBinaryEyeState: true),
            0.0,
            accuracy: 0.0001
        )
    }
}
