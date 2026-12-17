// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

@testable import Parvitar
import XCTest

final class AppProcessIdentityTests: XCTestCase {
    private let installedApp = "/Applications/Parvitar.app/Contents/MacOS/Parvitar"
    private let uninstalledApp = "/Users/paul/Downloads/Parvitar.app/Contents/MacOS/Parvitar"

    func testInstalledAppIsAccepted() {
        XCTAssertTrue(
            AppProcessIdentity.isAppExecutable(installedApp, requireApplicationsFolder: true),
            "the installed app must be accepted"
        )
    }

    func testInstalledAppInSubfolderIsAccepted() {
        let path = "/Applications/Utilities/Parvitar.app/Contents/MacOS/Parvitar"
        XCTAssertTrue(AppProcessIdentity.isAppExecutable(path, requireApplicationsFolder: true))
    }

    func testAppOutsideApplicationsIsOnlyAcceptedWhenNotRequired() {
        XCTAssertFalse(
            AppProcessIdentity.isAppExecutable(uninstalledApp, requireApplicationsFolder: true),
            "a release build must only accept the installed app"
        )
        XCTAssertTrue(
            AppProcessIdentity.isAppExecutable(uninstalledApp, requireApplicationsFolder: false),
            "debug builds also run from Xcode and the build folder"
        )
    }

    func testOtherExecutablesAreRejected() {
        let others = [
            "/Applications/Parvitar.app/Contents/MacOS/ParvitarHelper",
            "/Applications/Parvitar.app/Contents/Library/SystemExtensions/dev.probello.Parvitar.Extension.systemextension/Contents/MacOS/dev.probello.Parvitar.Extension",
            "/Applications/Other.app/Contents/MacOS/Parvitar",
            "/Applications/Parvitar.app/Contents/MacOS/Parvitar/",
            "/bin/sleep",
            ""
        ]
        for path in others {
            XCTAssertFalse(AppProcessIdentity.isAppExecutable(path, requireApplicationsFolder: true), path)
            XCTAssertFalse(AppProcessIdentity.isAppExecutable(path, requireApplicationsFolder: false), path)
        }
    }

    func testExecutablePathOfRunningProcesses() throws {
        // The test host is Parvitar.app itself.
        let hostPath = AppProcessIdentity.executablePath(ofPID: getpid())
        XCTAssertNotNil(hostPath)
        XCTAssertTrue(
            AppProcessIdentity.isAppExecutable(hostPath ?? "", requireApplicationsFolder: false),
            "unexpected host path: \(hostPath ?? "nil")"
        )

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { child.terminate() }

        let childPath = AppProcessIdentity.executablePath(ofPID: child.processIdentifier)
        XCTAssertEqual(childPath?.hasSuffix("/bin/sleep"), true)
        XCTAssertFalse(AppProcessIdentity.isAppExecutable(childPath ?? "", requireApplicationsFolder: false))
    }

    func testExecutablePathIsNilForInvalidPIDs() {
        XCTAssertNil(AppProcessIdentity.executablePath(ofPID: 0))
        XCTAssertNil(AppProcessIdentity.executablePath(ofPID: -1))
    }
}
