// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Darwin
import Foundation
import os

extension ExtensionInstaller {
    func performInstallPreflight() throws -> ExtensionMetadata {
        let bundlePath = Bundle.main.bundlePath
        let canonicalPath = URL(fileURLWithPath: bundlePath).resolvingSymlinksInPath().path
        let executablePath = currentProcessExecutablePath()
            ?? Bundle.main.executablePath
            ?? "unknown"
        let isBundleInApplications = bundlePath.hasPrefix("/Applications/")
        let isCanonicalInApplications = canonicalPath.hasPrefix("/Applications/")
        let isExecutableInApplications = executablePath.hasPrefix("/Applications/")

        logger.info("App bundle path: \(bundlePath, privacy: .public)")
        logger.info("App canonical path: \(canonicalPath, privacy: .public)")
        logger.info("App executable path: \(executablePath, privacy: .public)")
        logger.info("App in /Applications (bundle path): \(isBundleInApplications)")
        logger.info("App in /Applications (canonical path): \(isCanonicalInApplications)")
        logger.info("App in /Applications (executable path): \(isExecutableInApplications)")

        // Require canonical bundle path and actual executable path to be under /Applications.
        guard isCanonicalInApplications, isExecutableInApplications else {
            throw PreflightError.notInApplications(
                bundlePath: bundlePath,
                canonicalPath: canonicalPath,
                executablePath: executablePath
            )
        }

        let metadata = try discoverEmbeddedExtensionMetadata()
        updateSigningReadinessStatus(extensionPath: metadata.bundlePath)
        return metadata
    }

    func refreshExpectedVersionMetadata() {
        do {
            let metadata = try discoverEmbeddedExtensionMetadata()
            expectedBundleVersion = metadata.bundleVersion
            expectedBundleShortVersion = metadata.bundleShortVersion
            updateSigningReadinessStatus(extensionPath: metadata.bundlePath)
            expectedExtensionVersion = Self.formattedVersion(
                shortVersion: metadata.bundleShortVersion,
                bundleVersion: metadata.bundleVersion
            )
            updateVersionSanityStatus()
        } catch {
            expectedBundleVersion = nil
            expectedBundleShortVersion = nil
            expectedExtensionVersion = "Unknown"
            signingReadinessWarning = nil
            updateVersionSanityStatus()
            logger.warning("Failed to read embedded extension version metadata: \(error.localizedDescription, privacy: .public)")
        }
    }

    func discoverEmbeddedExtensionMetadata() throws -> ExtensionMetadata {
        let bundlePath = Bundle.main.bundlePath
        let searchedDirectories = [
            (bundlePath as NSString).appendingPathComponent("Contents/Extensions"),
            (bundlePath as NSString).appendingPathComponent("Contents/Library/SystemExtensions")
        ]
        var discoveredBundleIdentifiers: [String] = []

        for directory in searchedDirectories where FileManager.default.fileExists(atPath: directory) {
            logger.info("Checking embedded extensions in: \(directory, privacy: .public)")

            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
                continue
            }

            for entry in entries where entry.hasSuffix(".systemextension") {
                let extensionPath = (directory as NSString).appendingPathComponent(entry)
                do {
                    let metadata = try loadExtensionMetadata(at: extensionPath)
                    discoveredBundleIdentifiers.append(metadata.bundleIdentifier)

                    if metadata.bundleIdentifier == ParvitarConstants.extensionBundleID {
                        return metadata
                    }
                } catch {
                    logger.error("Invalid embedded extension at \(extensionPath, privacy: .public)")
                    logger.error("Embedded extension metadata error: \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        throw PreflightError.missingEmbeddedExtension(
            expectedBundleIdentifier: ParvitarConstants.extensionBundleID,
            searchedDirectories: searchedDirectories,
            discoveredBundleIdentifiers: discoveredBundleIdentifiers
        )
    }

    func loadExtensionMetadata(at extensionPath: String) throws -> ExtensionMetadata {
        let infoPlistPath = (extensionPath as NSString).appendingPathComponent("Contents/Info.plist")
        guard
            let plistData = try? Data(contentsOf: URL(fileURLWithPath: infoPlistPath)),
            let plist = try? PropertyListSerialization.propertyList(
                from: plistData,
                format: nil
            ) as? [String: Any],
            let bundleIdentifier = plist["CFBundleIdentifier"] as? String,
            let executableName = plist["CFBundleExecutable"] as? String,
            let bundleVersion = plist["CFBundleVersion"] as? String,
            let bundleShortVersion = plist["CFBundleShortVersionString"] as? String
        else {
            throw PreflightError.malformedExtensionInfo(extensionPath: extensionPath)
        }

        let executablePath = (extensionPath as NSString).appendingPathComponent(
            "Contents/MacOS/\(executableName)"
        )
        guard FileManager.default.fileExists(atPath: executablePath) else {
            throw PreflightError.missingExecutable(
                extensionPath: extensionPath,
                executableName: executableName
            )
        }

        return ExtensionMetadata(
            bundlePath: extensionPath,
            bundleIdentifier: bundleIdentifier,
            executableName: executableName,
            bundleVersion: bundleVersion,
            bundleShortVersion: bundleShortVersion
        )
    }

    func updateVersionSanityStatus() {
        guard
            let expectedBundleVersion,
            let expectedBundleShortVersion,
            let installedBundleVersion,
            let installedBundleShortVersion
        else {
            extensionVersionWarning = nil
            return
        }

        let versionMatches =
            expectedBundleVersion == installedBundleVersion &&
            expectedBundleShortVersion == installedBundleShortVersion

        extensionVersionWarning = versionMatches
            ? nil
            : """
            Installed extension version (\(installedExtensionVersion)) does not match
            the version embedded in this app (\(expectedExtensionVersion)).
            macOS may still be using an older extension. Try uninstalling and reinstalling the extension.
            """
    }

    func updateSigningReadinessStatus(extensionPath: String) {
        let appPath = Bundle.main.bundlePath
        let appIdentity = codeSignIdentity(for: appPath)
        let extensionIdentity = codeSignIdentity(for: extensionPath)

        var warnings: [String] = []

        if let appTeamID = appIdentity?.teamIdentifier,
           let extensionTeamID = extensionIdentity?.teamIdentifier,
           appTeamID != extensionTeamID {
            warnings.append(
                "App Team ID (\(appTeamID)) does not match extension Team ID (\(extensionTeamID))."
            )
        }

        let appAuthority = appIdentity?.authorities.first ?? "unknown"
        let extensionAuthority = extensionIdentity?.authorities.first ?? "unknown"

        let appHasDeveloperID = appIdentity?.authorities.contains(where: {
            $0.localizedCaseInsensitiveContains("Developer ID Application")
        }) ?? false
        let extensionHasDeveloperID = extensionIdentity?.authorities.contains(where: {
            $0.localizedCaseInsensitiveContains("Developer ID Application")
        }) ?? false

        if !appHasDeveloperID || !extensionHasDeveloperID {
            warnings.append(
                """
                App/extension are not both signed with Developer ID Application. \
                System extension activation may fail on clean systems. \
                Current authorities: app=\(appAuthority), extension=\(extensionAuthority).
                """
            )
        }

        signingReadinessWarning = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
        if let signingReadinessWarning {
            logger.warning("\(signingReadinessWarning, privacy: .public)")
        }
    }

    func codeSignIdentity(for path: String) -> CodeSignIdentity? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dv", "--verbose=4", path]

        let outputPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = outputPipe

        do {
            try process.run()
        } catch {
            logger.debug("codesign invocation failed for \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
        process.waitUntilExit()

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: outputData, encoding: .utf8), !output.isEmpty else {
            return nil
        }

        let lines = output.split(whereSeparator: \.isNewline)
        let authorities = lines.compactMap { line -> String? in
            guard line.hasPrefix("Authority=") else { return nil }
            return String(line.dropFirst("Authority=".count))
        }

        let teamIdentifier = lines.first(where: { $0.hasPrefix("TeamIdentifier=") }).map {
            String($0.dropFirst("TeamIdentifier=".count))
        }

        return CodeSignIdentity(teamIdentifier: teamIdentifier, authorities: authorities)
    }

    static func formattedVersion(shortVersion: String, bundleVersion: String) -> String {
        if shortVersion == bundleVersion {
            return shortVersion
        }
        return "\(shortVersion) (\(bundleVersion))"
    }

    func isRunningFromApplications() -> Bool {
        let canonicalPath = URL(fileURLWithPath: Bundle.main.bundlePath).resolvingSymlinksInPath().path
        return canonicalPath.hasPrefix("/Applications/")
    }

    func runtimeDiagnosticsDescription() -> String {
        let bundlePath = Bundle.main.bundlePath
        let canonicalPath = URL(fileURLWithPath: bundlePath).resolvingSymlinksInPath().path
        let executablePath = currentProcessExecutablePath()
            ?? Bundle.main.executablePath
            ?? "unknown"
        let processID = ProcessInfo.processInfo.processIdentifier

        return """
        Runtime bundle path: \(bundlePath)
        Runtime canonical path: \(canonicalPath)
        Runtime executable path: \(executablePath)
        Process ID: \(processID)
        """
    }

    func currentProcessExecutablePath() -> String? {
        let bufferSize = 4096
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let pathLength = proc_pidpath(
            getpid(),
            &buffer,
            UInt32(bufferSize)
        )
        guard pathLength > 0 else {
            return nil
        }
        return String(cString: buffer)
    }
}
