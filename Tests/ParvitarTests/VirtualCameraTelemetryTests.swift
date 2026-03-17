// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class VirtualCameraTelemetryTests: XCTestCase {
    override func setUp() {
        super.setUp()
        VirtualCameraTelemetry.resetAll()
    }

    func testUpdateAndLoadAppSinkStats() {
        VirtualCameraTelemetry.updateAppSinkStats(
            attempted: 120,
            sent: 100,
            queueDrops: 15,
            enqueueErrors: 5,
            adaptiveStride: 2
        )

        let snapshot = VirtualCameraTelemetry.load()
        XCTAssertEqual(snapshot.appFramesAttempted, 120)
        XCTAssertEqual(snapshot.appFramesSent, 100)
        XCTAssertEqual(snapshot.appQueueFullDrops, 15)
        XCTAssertEqual(snapshot.appEnqueueErrors, 5)
        XCTAssertEqual(snapshot.appAdaptiveStride, 2)
    }

    func testUpdateAndLoadExtensionStats() {
        VirtualCameraTelemetry.updateExtensionConsumeErrors(7)
        VirtualCameraTelemetry.updateExtensionFallbackStats(bars: 11, image: 23)

        let snapshot = VirtualCameraTelemetry.load()
        XCTAssertEqual(snapshot.extensionConsumeErrors, 7)
        XCTAssertEqual(snapshot.extensionFallbackBarsFrames, 11)
        XCTAssertEqual(snapshot.extensionFallbackImageFrames, 23)
    }

    func testResetAllClearsCounters() {
        VirtualCameraTelemetry.updateAppSinkStats(
            attempted: 10,
            sent: 9,
            queueDrops: 1,
            enqueueErrors: 1,
            adaptiveStride: 3
        )
        VirtualCameraTelemetry.updateExtensionConsumeErrors(4)
        VirtualCameraTelemetry.updateExtensionFallbackStats(bars: 5, image: 6)

        VirtualCameraTelemetry.resetAll()
        let snapshot = VirtualCameraTelemetry.load()
        XCTAssertEqual(snapshot.appFramesAttempted, 0)
        XCTAssertEqual(snapshot.appFramesSent, 0)
        XCTAssertEqual(snapshot.appQueueFullDrops, 0)
        XCTAssertEqual(snapshot.appEnqueueErrors, 0)
        XCTAssertEqual(snapshot.appAdaptiveStride, 1)
        XCTAssertEqual(snapshot.extensionConsumeErrors, 0)
        XCTAssertEqual(snapshot.extensionFallbackBarsFrames, 0)
        XCTAssertEqual(snapshot.extensionFallbackImageFrames, 0)
    }
}
