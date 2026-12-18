// SPDX-License-Identifier: MIT

import CoreGraphics
@testable import Parvitar
import XCTest

final class VisionTrackerBlendshapeMappingTests: XCTestCase {
    func testRolledClosedLipsDoNotOpenJaw() throws {
        let mouth = try XCTUnwrap(VisionTrackerBlendshapeMapping.mouthGeometry(
            outer: [CGPoint(x: 0, y: 0), CGPoint(x: 0.4, y: 0.5), CGPoint(x: 1, y: 1), CGPoint(x: 0.5, y: 0.4)],
            inner: [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.75)]
        ))
        XCTAssertEqual(mouth.gap, 0, accuracy: 0.0001)
        XCTAssertGreaterThan(mouth.height, 0.1)
        XCTAssertNil(VisionTrackerBlendshapeMapping.mouthGeometry(outer: [], inner: []))
    }

    func testEyeAspectRatioIsInvariantToRoll() {
        let eye = [
            CGPoint(x: -1.0, y: 0.0), CGPoint(x: -0.5, y: 0.12),
            CGPoint(x: 0.5, y: 0.12), CGPoint(x: 1.0, y: 0.0),
            CGPoint(x: 0.5, y: -0.12), CGPoint(x: -0.5, y: -0.12)
        ]
        let angle = CGFloat.pi / 3
        let rolled = eye.map { point in
            CGPoint(
                x: point.x * cos(angle) - point.y * sin(angle),
                y: point.x * sin(angle) + point.y * cos(angle)
            )
        }

        let baseline = VisionTrackerBlendshapeMapping.eyeAspectRatio(points: eye)
        let rotated = VisionTrackerBlendshapeMapping.eyeAspectRatio(points: rolled)
        XCTAssertEqual(rotated, baseline, accuracy: 0.001)
    }
}
