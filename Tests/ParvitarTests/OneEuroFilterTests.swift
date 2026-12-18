// SPDX-License-Identifier: MIT

@testable import Parvitar
import XCTest

final class OneEuroFilterTests: XCTestCase {
    func testNonFiniteTimestampDoesNotPoisonSubsequentSamples() {
        let filter = OneEuroFilter1D(minCutoff: 1.0, beta: 0.0)

        XCTAssertEqual(filter.filter(0.0, timestamp: 0.0), 0.0)
        XCTAssertEqual(filter.filter(1.0, timestamp: .nan), 0.0)

        let recovered = filter.filter(1.0, timestamp: 1.0)
        XCTAssertTrue(recovered.isFinite)
        XCTAssertGreaterThan(recovered, 0.0)
    }

    func testReorderedTimestampResetsTimingWithoutJumpingValue() {
        let filter = OneEuroFilter1D(minCutoff: 1.0, beta: 0.0)

        _ = filter.filter(0.0, timestamp: 1.0)
        let settled = filter.filter(1.0, timestamp: 2.0)
        XCTAssertEqual(filter.filter(0.0, timestamp: 1.5), settled)

        let recovered = filter.filter(1.0, timestamp: 1.6)
        XCTAssertTrue(recovered.isFinite)
        XCTAssertGreaterThan(recovered, settled)
    }
}
