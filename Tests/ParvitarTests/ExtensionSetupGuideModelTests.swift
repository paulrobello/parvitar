// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

@MainActor
final class ExtensionSetupGuideModelTests: XCTestCase {
    private let installedApp = true

    func testGuideIsNilUntilTheExtensionStateIsKnown() {
        XCTAssertNil(
            ExtensionSetupGuideModel.make(
                installState: .uninstalled,
                isRunningFromApplications: installedApp,
                hasResolvedStatus: false,
                needsUpdate: false
            )
        )
    }

    func testAppOutsideApplicationsComesFirst() {
        let guide = ExtensionSetupGuideModel.make(
            installState: .failed,
            isRunningFromApplications: false,
            hasResolvedStatus: true,
            needsUpdate: false
        )
        XCTAssertEqual(guide?.phase, .needsAppInApplications)
        XCTAssertEqual(guide?.steps.first?.status, .current)
        XCTAssertEqual(guide?.steps.first?.title, "Move Parvitar to the Applications folder")
    }

    func testPhaseForEachInstallState() {
        let cases: [(ExtensionInstaller.InstallState, Bool, ExtensionSetupGuideModel.Phase)] = [
            (.uninstalled, false, .readyToInstall),
            (.unknown, false, .readyToInstall),
            (.uninstalling, false, .readyToInstall),
            (.installing, false, .installing),
            (.awaitingApproval, false, .awaitingApproval),
            (.failed, false, .failed),
            (.installed, false, .ready),
            (.installed, true, .needsUpdate)
        ]
        for (state, needsUpdate, phase) in cases {
            let guide = ExtensionSetupGuideModel.make(
                installState: state,
                isRunningFromApplications: installedApp,
                hasResolvedStatus: true,
                needsUpdate: needsUpdate
            )
            XCTAssertEqual(guide?.phase, phase, "\(state) needsUpdate=\(needsUpdate)")
            let activeSteps = guide?.steps.filter { $0.status == .current || $0.status == .failed } ?? []
            XCTAssertEqual(activeSteps.count, 1, "exactly one active step")
        }
    }

    func testFirstInstallWalksThroughInstallApprovalAndCameraChoice() {
        let guide = ExtensionSetupGuideModel.make(
            installState: .uninstalled,
            isRunningFromApplications: installedApp,
            hasResolvedStatus: true,
            needsUpdate: false
        )
        XCTAssertEqual(
            guide?.steps.map(\.status),
            [.current, .pending, .pending]
        )
        XCTAssertTrue(guide?.steps[1].title.contains("System Settings") == true)
        XCTAssertTrue(guide?.steps[2].title.contains(ParvitarConstants.cameraDeviceName) == true)
        XCTAssertTrue(
            guide?.steps.dropFirst().allSatisfy { $0.detail == nil } == true,
            "instructions wait until a step becomes current"
        )
    }

    func testAwaitingApprovalHasInstallDone() {
        let guide = ExtensionSetupGuideModel.make(
            installState: .awaitingApproval,
            isRunningFromApplications: installedApp,
            hasResolvedStatus: true,
            needsUpdate: false
        )
        XCTAssertEqual(
            guide?.steps.map(\.status),
            [.done, .current, .pending]
        )
    }

    func testFailedInstallMarksTheInstallStepFailed() {
        let guide = ExtensionSetupGuideModel.make(
            installState: .failed,
            isRunningFromApplications: installedApp,
            hasResolvedStatus: true,
            needsUpdate: false
        )
        XCTAssertEqual(guide?.steps.first?.status, .failed)
    }

    func testReadyGuideOnlyAsksForTheCameraChoice() {
        let guide = ExtensionSetupGuideModel.make(
            installState: .installed,
            isRunningFromApplications: installedApp,
            hasResolvedStatus: true,
            needsUpdate: false
        )
        XCTAssertEqual(guide?.phase, .ready)
        XCTAssertEqual(guide?.steps.map(\.status), [.current])
    }

    // MARK: - Installer attention state

    func testAttentionStateFollowsTheQueriedExtensionState() {
        let installer = ExtensionInstaller()

        // The first status query has not answered yet, so a healthy install must not be flagged.
        XCTAssertFalse(installer.needsAttention)

        installer.updateState(from: [])
        XCTAssertTrue(installer.needsAttention)

        // An installed build matching the one embedded in this app needs nothing from the user.
        installer.updateState(from: [
            snapshot(
                version: installer.expectedBundleVersion ?? "10",
                shortVersion: installer.expectedBundleShortVersion ?? "0.1.0",
                isEnabled: true
            )
        ])
        XCTAssertEqual(installer.installState, .installed)
        XCTAssertNil(installer.extensionVersionWarning)
        XCTAssertFalse(installer.needsAttention)

        // An installed build that differs from the embedded one has to be updated.
        installer.updateState(from: [snapshot(version: "999999", shortVersion: "0.1.0", isEnabled: true)])
        XCTAssertNotNil(installer.extensionVersionWarning)
        XCTAssertTrue(installer.needsAttention)
    }

    private func snapshot(
        version: String,
        shortVersion: String = "0.1.0",
        isEnabled: Bool
    ) -> ExtensionInstaller.ExtensionPropertiesSnapshot {
        ExtensionInstaller.ExtensionPropertiesSnapshot(
            bundleIdentifier: ParvitarConstants.extensionBundleID,
            bundleVersion: version,
            bundleShortVersion: shortVersion,
            isEnabled: isEnabled,
            isAwaitingUserApproval: false,
            isUninstalling: false
        )
    }
}
