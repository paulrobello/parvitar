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

    func testWristTargetMirrorsAroundTheViewCenterAndStaysInFront() {
        let view = VRMHandIKMath.FrontView(position: SIMD3(0, 1, 1), orientation: simd_quatf(real: 1, imag: .zero),
                                           verticalFOV: .pi / 6, aspect: 16 / 9)
        for span: Float in [0, 0.08, 0.3] {
            let wrist = SIMD2<Float>(0.75, 0.6)
            let normal = view.wristTarget(wrist: wrist, shoulderZ: 0, modelHeight: 1.6, mirrorMode: false, palmSpan: span)
            let mirrored = view.wristTarget(wrist: wrist, shoulderZ: 0, modelHeight: 1.6, mirrorMode: true, palmSpan: span)
            XCTAssertGreaterThan(normal.x, 0)
            XCTAssertGreaterThan(normal.z, 0)
            XCTAssertEqual(normal.x, -mirrored.x, accuracy: 0.0001)
            XCTAssertEqual(normal.y, mirrored.y, accuracy: 0.0001)
            XCTAssertEqual(normal.z, mirrored.z, accuracy: 0.0001)
        }
    }

    func testWristRemainsBehindNearPlaneWhenZoomedIn() {
        let view = VRMHandIKMath.FrontView(position: SIMD3(0, 1, 0.24), orientation: simd_quatf(real: 1, imag: .zero),
                                           verticalFOV: .pi / 6, aspect: 16 / 9)
        let point = view.wristTarget(wrist: SIMD2(0.5, 0.5), shoulderZ: 0.05, modelHeight: 1.6, mirrorMode: false, palmSpan: 0.25)
        XCTAssertEqual(point.x, 0)
        XCTAssertEqual(point.y, 1)
        XCTAssertGreaterThan(point.z, 0.05)
        XCTAssertLessThan(point.z, view.position.z - 0.01)
    }
}
