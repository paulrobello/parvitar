// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import simd
import XCTest

final class VRMHandIKMathTests: XCTestCase {
    func testSolveTwoBoneClampsFarTargetAndPreservesLengths() {
        let shoulder = SIMD3<Float>(0, 1.2, 0)
        let target = SIMD3<Float>(5.0, 3.0, 2.0)
        let upperLength: Float = 0.40
        let lowerLength: Float = 0.35

        let solution = VRMHandIKMath.solveTwoBone(
            shoulder: shoulder,
            target: target,
            upperLength: upperLength,
            lowerLength: lowerLength,
            bendSign: 1.0
        )

        XCTAssertNotNil(solution)
        guard let solution else { return }

        let upperSegment = simd_length(solution.elbow - shoulder)
        let lowerSegment = simd_length(solution.wrist - solution.elbow)
        let shoulderToWrist = simd_length(solution.wrist - shoulder)

        XCTAssertEqual(upperSegment, upperLength, accuracy: 0.001)
        XCTAssertEqual(lowerSegment, lowerLength, accuracy: 0.001)
        XCTAssertLessThanOrEqual(shoulderToWrist, upperLength + lowerLength)
        XCTAssertGreaterThan(shoulderToWrist, abs(upperLength - lowerLength))
    }

    func testSolveTwoBoneClampsNearTargetToMinimumReach() {
        let shoulder = SIMD3<Float>(0, 1.2, 0)
        let target = SIMD3<Float>(0.001, 1.2, 0.001)
        let upperLength: Float = 0.45
        let lowerLength: Float = 0.15

        let solution = VRMHandIKMath.solveTwoBone(
            shoulder: shoulder,
            target: target,
            upperLength: upperLength,
            lowerLength: lowerLength,
            bendSign: -1.0
        )

        XCTAssertNotNil(solution)
        guard let solution else { return }

        let shoulderToWrist = simd_length(solution.wrist - shoulder)
        XCTAssertEqual(shoulderToWrist, abs(upperLength - lowerLength), accuracy: 0.001)
        XCTAssertGreaterThan(solution.wrist.x, shoulder.x)
        XCTAssertGreaterThan(solution.wrist.z, shoulder.z)
    }

    func testWristTargetMirrorsHorizontalOffset() {
        let shoulder = SIMD3<Float>(0.1, 1.0, -0.2)
        let wrist = SIMD2<Float>(0.75, 0.5)
        let modelHeight: Float = 1.6
        let palmSpan: Float = 0.08

        let normal = VRMHandIKMath.wristTarget(
            wrist: wrist,
            shoulderCenter: shoulder,
            modelHeight: modelHeight,
            mirrorMode: false,
            palmSpan: palmSpan
        )
        let mirrored = VRMHandIKMath.wristTarget(
            wrist: wrist,
            shoulderCenter: shoulder,
            modelHeight: modelHeight,
            mirrorMode: true,
            palmSpan: palmSpan
        )

        XCTAssertGreaterThan(normal.x, shoulder.x)
        XCTAssertLessThan(mirrored.x, shoulder.x)
        XCTAssertEqual(normal.y, mirrored.y, accuracy: 0.0001)
        XCTAssertEqual(normal.z, mirrored.z, accuracy: 0.0001)
    }

    func testFaceRelativeWristTargetFollowsBodyAndStaysInFront() {
        let center = SIMD3<Float>(0.2, 1.1, 0.05)
        for mirror in [true, false] {
            let target = VRMHandIKMath.wristTarget(
                wrist: SIMD2(0.7, 0.4), shoulderCenter: center, modelHeight: 1.6,
                mirrorMode: mirror, palmSpan: 0, faceBounds: SIMD4(0.6, 0.5, 0.2, 0.4)
            )
            XCTAssertEqual(target.x, center.x, accuracy: 0.0001)
            XCTAssertEqual(target.y, center.y, accuracy: 0.0001)
            XCTAssertGreaterThan(target.z, center.z)
        }
    }
}
