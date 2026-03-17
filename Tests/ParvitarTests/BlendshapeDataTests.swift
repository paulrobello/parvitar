// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import simd
import XCTest

final class BlendshapeDataTests: XCTestCase {
    func testEmptyBlendshapeData() {
        let data = BlendshapeData.empty
        XCTAssertFalse(data.isFaceDetected)
        XCTAssertEqual(data.headRotation, .zero)
        XCTAssertEqual(data.headTranslation, .zero)
        XCTAssertTrue(data.gestures.isEmpty)
        XCTAssertFalse(data.leftHand.isDetected)
        XCTAssertFalse(data.rightHand.isDetected)

        for blendshape in Blendshape.allCases {
            XCTAssertEqual(data[blendshape], 0.0, "Expected \(blendshape.rawValue) to be 0.0")
        }
    }

    func testBlendshapeCount() {
        XCTAssertEqual(Blendshape.allCases.count, 52)
    }

    func testBlendshapeSubscript() {
        var data = BlendshapeData.empty
        data[.jawOpen] = 0.75
        XCTAssertEqual(data[.jawOpen], 0.75)
        XCTAssertEqual(data[.eyeBlinkLeft], 0.0)

        data.leftHand[.wrist] = SIMD2<Float>(0.2, 0.8)
        data.leftHand.setConfidence(0.9, for: .wrist)
        XCTAssertEqual(data.leftHand[.wrist], SIMD2<Float>(0.2, 0.8))
        XCTAssertEqual(data.leftHand.confidence(for: .wrist), 0.9)
        XCTAssertEqual(data.leftHand.confidence(for: .indexTip), 0.0)
    }

    func testBlendshapeValuesAreComplete() {
        let data = BlendshapeData.empty
        XCTAssertEqual(data.values.count, 52)

        // Verify all blendshapes are present
        for blendshape in Blendshape.allCases {
            XCTAssertNotNil(data.values[blendshape])
        }
    }
}
