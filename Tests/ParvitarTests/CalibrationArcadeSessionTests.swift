// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreGraphics
@testable import Parvitar
import XCTest

final class CalibrationArcadeSessionTests: XCTestCase {
    func testRelativeTargetPositionsMatchCalibrationLayout() {
        XCTAssertEqual(
            CalibrationArcadeSession.relativeTargetPosition(for: .top),
            CGPoint(x: 0, y: 1)
        )
        XCTAssertEqual(
            CalibrationArcadeSession.relativeTargetPosition(for: .left),
            CGPoint(x: -1.2, y: 0)
        )
        XCTAssertEqual(
            CalibrationArcadeSession.relativeTargetPosition(for: .right),
            CGPoint(x: 1.2, y: 0)
        )
        XCTAssertEqual(
            CalibrationArcadeSession.relativeTargetPosition(for: .chin),
            CGPoint(x: 0, y: -1)
        )
    }

    func testStabilityScoreRewardsSteadySamples() {
        let stableSamples: [CGPoint] = [
            CGPoint(x: 0.00, y: 1.00),
            CGPoint(x: 0.02, y: 0.99),
            CGPoint(x: -0.01, y: 1.01),
            CGPoint(x: 0.01, y: 1.02),
            CGPoint(x: -0.02, y: 0.98),
            CGPoint(x: 0.00, y: 1.00)
        ]
        let unstableSamples: [CGPoint] = [
            CGPoint(x: 0.30, y: 0.60),
            CGPoint(x: -0.35, y: 1.45),
            CGPoint(x: 0.40, y: 1.35),
            CGPoint(x: -0.28, y: 0.55),
            CGPoint(x: 0.25, y: 1.42)
        ]

        let stableScore = CalibrationArcadeSession.stabilityScore(
            samples: stableSamples,
            spreadTolerance: 0.5,
            requiredSamples: 5
        )
        let unstableScore = CalibrationArcadeSession.stabilityScore(
            samples: unstableSamples,
            spreadTolerance: 0.5,
            requiredSamples: 5
        )

        XCTAssertGreaterThan(stableScore, 0.8)
        XCTAssertLessThan(unstableScore, 0.6)
    }

    func testSessionCompletesWhenEachTimedPointCaptures() {
        var session = CalibrationArcadeSession(
            duration: 2.0,
            pointDuration: 0.15,
            requiredSamples: 3,
            spreadTolerance: 0.5
        )
        var currentTime: TimeInterval = 0
        session.start(at: currentTime)

        var captureAttempts: [ProceduralHandCalibrationPoint] = []
        var result: CalibrationArcadeResult?

        for _ in CalibrationArcadeSession.orderedPoints {
            for _ in 0 ..< 4 {
                currentTime += 0.05
                let event = session.step(
                    now: currentTime,
                    relativeWrist: CGPoint(x: 0.2, y: -0.3),
                    capturePoint: { capturedPoint in
                        captureAttempts.append(capturedPoint)
                        return true
                    }
                )
                if let finished = event.finishedResult {
                    result = finished
                }
            }
        }

        XCTAssertEqual(captureAttempts, CalibrationArcadeSession.orderedPoints)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.completedPoints.count, 4)
        XCTAssertFalse(result?.timedOut ?? true)
        XCTAssertGreaterThanOrEqual(result?.totalScore ?? 0, 80)
        XCTAssertGreaterThan(result?.confidence ?? 0, 0.8)
    }

    func testCaptureFailureRetriesTwiceThenAborts() {
        var session = CalibrationArcadeSession(
            duration: 5.0,
            pointDuration: 0.15,
            requiredSamples: 3,
            spreadTolerance: 0.5,
            maxCaptureRetries: 2
        )
        session.start(at: 0)

        var currentTime: TimeInterval = 0
        var failureEvents: [ProceduralHandCalibrationPoint] = []
        var attemptedCaptureCount = 0
        var result: CalibrationArcadeResult?

        for _ in 0 ..< 20 {
            currentTime += 0.05
            let event = session.step(
                now: currentTime,
                relativeWrist: CGPoint(x: 0.1, y: 0.1),
                capturePoint: { _ in
                    attemptedCaptureCount += 1
                    return false
                }
            )
            if let failed = event.captureFailedPoint {
                failureEvents.append(failed)
            }
            if let finished = event.finishedResult {
                result = finished
                break
            }
        }

        XCTAssertEqual(attemptedCaptureCount, 3)
        XCTAssertEqual(failureEvents, [.top, .top, .top])
        XCTAssertNotNil(result)
        XCTAssertTrue(result?.aborted ?? false)
        XCTAssertFalse(result?.timedOut ?? true)
        XCTAssertEqual(session.activePoint, nil)
        XCTAssertTrue(session.completedPoints.isEmpty)
        XCTAssertFalse(session.isRunning)
    }

    func testSessionTimesOutWithoutCaptures() {
        var session = CalibrationArcadeSession(
            duration: 0.35,
            pointDuration: 1.0,
            requiredSamples: 3,
            spreadTolerance: 0.5
        )
        session.start(at: 0)

        var currentTime: TimeInterval = 0
        var result: CalibrationArcadeResult?

        for _ in 0 ..< 10 {
            currentTime += 0.05
            let event = session.step(
                now: currentTime,
                relativeWrist: nil,
                capturePoint: { _ in true }
            )
            if let finished = event.finishedResult {
                result = finished
                break
            }
        }

        XCTAssertNotNil(result)
        XCTAssertTrue(result?.timedOut ?? false)
        XCTAssertFalse(result?.aborted ?? true)
        XCTAssertEqual(result?.totalScore, 0)
        XCTAssertEqual(result?.confidence, 0)
        XCTAssertFalse(session.isRunning)
    }
}
