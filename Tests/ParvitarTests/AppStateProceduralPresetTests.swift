// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class AppStateProceduralPresetTests: XCTestCase {
    private var defaultsSuiteName = ""
    private var testDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaultsSuiteName = "parvitar.tests.appstate.presets.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: defaultsSuiteName)
        testDefaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: defaultsSuiteName)
        testDefaults = nil
        defaultsSuiteName = ""
        super.tearDown()
    }

    @MainActor
    func testRenameProceduralPresetKeepsIDAndUpdatesName() throws {
        let appState = AppState(defaults: testDefaults)
        let saved = try XCTUnwrap(appState.saveProceduralAvatarPreset(named: "Retro"))
        let renamed = appState.renameProceduralAvatarPreset(id: saved.id, to: "Retro Night")

        XCTAssertEqual(renamed?.id, saved.id)
        XCTAssertEqual(renamed?.name, "Retro Night")
        XCTAssertEqual(appState.proceduralAvatarPresets.count, 1)
    }

    @MainActor
    func testRenameProceduralPresetRejectsConflictingNames() throws {
        let appState = AppState(defaults: testDefaults)
        _ = try XCTUnwrap(appState.saveProceduralAvatarPreset(named: "Preset A"))
        let second = try XCTUnwrap(appState.saveProceduralAvatarPreset(named: "Preset B"))
        let result = appState.renameProceduralAvatarPreset(id: second.id, to: "Preset A")

        XCTAssertNil(result)
        XCTAssertEqual(appState.proceduralAvatarPreset(id: second.id)?.name, "Preset B")
    }

    @MainActor
    func testDuplicateProceduralPresetGeneratesUniqueCopyNames() throws {
        let appState = AppState(defaults: testDefaults)
        let source = try XCTUnwrap(appState.saveProceduralAvatarPreset(named: "Sketch Pack"))
        let copyOne = appState.duplicateProceduralAvatarPreset(id: source.id, named: nil)
        let copyTwo = appState.duplicateProceduralAvatarPreset(id: source.id, named: nil)

        XCTAssertEqual(copyOne?.name, "Sketch Pack Copy")
        XCTAssertEqual(copyTwo?.name, "Sketch Pack Copy 2")
        XCTAssertNotEqual(copyOne?.id, source.id)
        XCTAssertNotEqual(copyTwo?.id, source.id)
    }

    @MainActor
    func testDuplicateProceduralPresetUsesProvidedNameWhenAvailable() throws {
        let appState = AppState(defaults: testDefaults)
        let source = try XCTUnwrap(appState.saveProceduralAvatarPreset(named: "Daily"))
        let duplicate = appState.duplicateProceduralAvatarPreset(id: source.id, named: "Stream Set")

        XCTAssertEqual(duplicate?.name, "Stream Set")
        XCTAssertNotEqual(duplicate?.id, source.id)
    }
}
