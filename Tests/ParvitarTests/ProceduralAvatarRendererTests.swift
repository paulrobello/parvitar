// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class ProceduralAvatarRendererTests: XCTestCase {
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
