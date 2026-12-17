// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class AppVersionTests: XCTestCase {
    func testBundleCarriesAStampedVersion() throws {
        let shortVersion = try XCTUnwrap(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            "CFBundleShortVersionString is empty: MARKETING_VERSION is not reaching Info.plist"
        )
        let build = try XCTUnwrap(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            "CFBundleVersion is empty: CURRENT_PROJECT_VERSION is not reaching Info.plist"
        )

        XCTAssertNotNil(
            shortVersion.wholeMatch(of: /\d+\.\d+\.\d+/),
            "unexpected CFBundleShortVersionString: \(shortVersion)"
        )
        XCTAssertNotNil(build.wholeMatch(of: /\d+/), "unexpected CFBundleVersion: \(build)")
    }
}
