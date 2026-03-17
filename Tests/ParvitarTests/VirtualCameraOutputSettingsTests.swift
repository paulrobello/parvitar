// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class VirtualCameraOutputSettingsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        VirtualCameraOutputSettings.saveProfile(.hd720p30)
    }

    func testSaveAndLoadOutputProfile() {
        for profile in VirtualCameraOutputProfile.allCases {
            VirtualCameraOutputSettings.saveProfile(profile)
            XCTAssertEqual(VirtualCameraOutputSettings.loadProfile(), profile)
        }
    }

    func testProfileDimensionsAndFps() {
        XCTAssertEqual(VirtualCameraOutputProfile.hd720p30.width, 1280)
        XCTAssertEqual(VirtualCameraOutputProfile.hd720p30.height, 720)
        XCTAssertEqual(VirtualCameraOutputProfile.hd720p30.framesPerSecond, 30)

        XCTAssertEqual(VirtualCameraOutputProfile.fullHD1080p30.width, 1920)
        XCTAssertEqual(VirtualCameraOutputProfile.fullHD1080p30.height, 1080)
        XCTAssertEqual(VirtualCameraOutputProfile.fullHD1080p30.framesPerSecond, 30)

        XCTAssertEqual(VirtualCameraOutputProfile.hd720p60.width, 1280)
        XCTAssertEqual(VirtualCameraOutputProfile.hd720p60.height, 720)
        XCTAssertEqual(VirtualCameraOutputProfile.hd720p60.framesPerSecond, 60)
    }
}
