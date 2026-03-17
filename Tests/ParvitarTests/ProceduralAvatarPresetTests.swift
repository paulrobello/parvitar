// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
@testable import Parvitar
import XCTest

final class ProceduralAvatarPresetTests: XCTestCase {
    func testPresetCodableRoundTripPreservesStylesTogglesAndColors() throws {
        let preset = ProceduralAvatarPreset(
            id: UUID(),
            name: "Stream Neon",
            hairStyle: .long,
            fillSpikeHair: true,
            handStyle: .wireframe,
            accessories: ProceduralAccessoryPreset(
                showNecktie: false,
                showAntennae: true,
                showGlasses: true,
                showEarrings: true,
                showNecklace: false,
                showBeanie: true,
                showDHHeadphones: true,
                showDHHeadphoneMic: false
            ),
            colors: ProceduralColorSetPreset(
                strokeColor: ProceduralPresetColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1.0),
                handColor: ProceduralPresetColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1.0),
                headFillColor: ProceduralPresetColor(red: 0.3, green: 0.4, blue: 0.5, alpha: 1.0),
                eyeBackgroundColor: ProceduralPresetColor(red: 0.4, green: 0.5, blue: 0.6, alpha: 1.0),
                eyePupilColor: ProceduralPresetColor(red: 0.5, green: 0.6, blue: 0.7, alpha: 1.0),
                eyeStrokeColor: ProceduralPresetColor(red: 0.6, green: 0.7, blue: 0.8, alpha: 1.0),
                hairColor: ProceduralPresetColor(red: 0.7, green: 0.8, blue: 0.9, alpha: 1.0),
                mouthColor: ProceduralPresetColor(red: 0.8, green: 0.1, blue: 0.2, alpha: 1.0),
                mouthFillColor: ProceduralPresetColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1.0),
                necktieColor: ProceduralPresetColor(red: 0.1, green: 0.9, blue: 0.3, alpha: 1.0),
                antennaColor: ProceduralPresetColor(red: 0.2, green: 0.8, blue: 0.4, alpha: 1.0),
                glassesColor: ProceduralPresetColor(red: 0.3, green: 0.7, blue: 0.5, alpha: 1.0),
                glassesFillColor: ProceduralPresetColor(red: 0.4, green: 0.6, blue: 0.6, alpha: 0.8),
                earringsColor: ProceduralPresetColor(red: 0.5, green: 0.5, blue: 0.7, alpha: 1.0),
                necklaceColor: ProceduralPresetColor(red: 0.6, green: 0.4, blue: 0.8, alpha: 1.0),
                beanieColor: ProceduralPresetColor(red: 0.7, green: 0.3, blue: 0.9, alpha: 1.0),
                dhHeadphoneColor: ProceduralPresetColor(red: 0.8, green: 0.2, blue: 1.0, alpha: 1.0)
            )
        )

        let encoded = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(ProceduralAvatarPreset.self, from: encoded)

        XCTAssertEqual(decoded, preset)
    }

    func testPresetColorBuildsNSColorFromStoredComponents() {
        let stored = ProceduralPresetColor(red: 0.12, green: 0.34, blue: 0.56, alpha: 0.78)
        let restored = stored.nsColor

        XCTAssertEqual(Double(restored.redComponent), 0.12, accuracy: 0.001)
        XCTAssertEqual(Double(restored.greenComponent), 0.34, accuracy: 0.001)
        XCTAssertEqual(Double(restored.blueComponent), 0.56, accuracy: 0.001)
        XCTAssertEqual(Double(restored.alphaComponent), 0.78, accuracy: 0.001)
    }
}
