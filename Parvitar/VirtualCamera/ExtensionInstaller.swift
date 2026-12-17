// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import os
import SystemExtensions

/// Manages the lifecycle of the Parvitar camera extension (install/uninstall).
@MainActor
@Observable
final class ExtensionInstaller: NSObject {
    enum PreflightError: LocalizedError {
        case notInApplications(bundlePath: String, canonicalPath: String, executablePath: String)
        case missingEmbeddedExtension(
            expectedBundleIdentifier: String,
            searchedDirectories: [String],
            discoveredBundleIdentifiers: [String]
        )
        case malformedExtensionInfo(extensionPath: String)
        case missingExecutable(extensionPath: String, executableName: String)

        var errorDescription: String? {
            switch self {
            case let .notInApplications(bundlePath, canonicalPath, executablePath):
                return """
                Camera extension install requires launching Parvitar from /Applications.
                Current app path: \(bundlePath)
                Canonical path: \(canonicalPath)
                Executable path: \(executablePath)

                Fix: move Parvitar to the Applications folder and open it from there.
                """
            case let .missingEmbeddedExtension(expectedBundleIdentifier, searchedDirectories, discoveredBundleIdentifiers):
                let searched = searchedDirectories.joined(separator: ", ")
                let discovered = discoveredBundleIdentifiers.isEmpty
                    ? "none"
                    : discoveredBundleIdentifiers.joined(separator: ", ")
                return """
                Embedded system extension \(expectedBundleIdentifier) was not found.
                Searched: \(searched)
                Discovered extension bundle identifiers: \(discovered)
                """
            case let .malformedExtensionInfo(extensionPath):
                return "Embedded extension has invalid Info.plist at \(extensionPath)"
            case let .missingExecutable(extensionPath, executableName):
                return "Embedded extension executable \(executableName) is missing at \(extensionPath)"
            }
        }
    }

    struct ExtensionMetadata {
        let bundlePath: String
        let bundleIdentifier: String
        let executableName: String
        let bundleVersion: String
        let bundleShortVersion: String
    }

    struct ExtensionPropertiesSnapshot: Sendable {
        let bundleIdentifier: String
        let bundleVersion: String
        let bundleShortVersion: String
        let isEnabled: Bool
        let isAwaitingUserApproval: Bool
        let isUninstalling: Bool
    }

    struct CodeSignIdentity {
        let teamIdentifier: String?
        let authorities: [String]
    }

    let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ExtensionInstaller"
    )

    var installState: InstallState = .unknown
    var lastError: String?
    var expectedExtensionVersion: String = "Unknown"
    private(set) var installedExtensionVersion: String = "Not installed"
    var extensionVersionWarning: String?
    var signingReadinessWarning: String?
    /// True once the first status query has answered. Until then the install state is not yet known.
    private(set) var hasResolvedStatus = false

    /// Whether the camera extension is missing or needs the user's attention.
    var needsAttention: Bool {
        guard hasResolvedStatus else {
            return false
        }
        if installState != .installed || extensionVersionWarning != nil {
            return true
        }
        return AppProcessIdentity.requiresApplicationsFolder && !isRunningFromApplications()
    }

    /// Whether Uninstall can work. macOS matches the installed extension against the build embedded in
    /// this app, so only a matching installed build can be uninstalled.
    var canUninstall: Bool {
        installedBundleVersion != nil && extensionVersionWarning == nil
    }

    var expectedBundleVersion: String?
    var expectedBundleShortVersion: String?
    var installedBundleVersion: String?
    var installedBundleShortVersion: String?

    enum InstallState: String {
        case unknown
        case installing
        case awaitingApproval = "awaiting approval"
        case installed
        case uninstalling
        case uninstalled
        case failed
    }

    var activationContinuation: CheckedContinuation<Void, Error>?
    var activeOperationRequest: OSSystemExtensionRequest?
    var activeOperationRequestID: ObjectIdentifier?
    var activeStatusRequest: OSSystemExtensionRequest?
    var activeStatusRequestID: ObjectIdentifier?
    var statusPollTask: Task<Void, Never>?

    override init() {
        super.init()
        refreshExpectedVersionMetadata()
        startStatusPolling()
    }

    /// Installs (activates) the camera extension.
    func install() async throws {
        installState = .installing
        lastError = nil
        activationContinuation = nil
        activeOperationRequest = nil
        activeOperationRequestID = nil
        logger.info("Requesting extension activation for: \(ParvitarConstants.extensionBundleID, privacy: .public)")
        do {
            let extensionMetadata = try performInstallPreflight()
            logger.info("Preflight passed for embedded extension \(extensionMetadata.bundleIdentifier, privacy: .public)")
            logger.info("Embedded extension path: \(extensionMetadata.bundlePath, privacy: .public)")

            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                activationContinuation = continuation
                let request = OSSystemExtensionRequest.activationRequest(
                    forExtensionWithIdentifier: ParvitarConstants.extensionBundleID,
                    queue: .main
                )
                request.delegate = self
                activeOperationRequest = request
                activeOperationRequestID = ObjectIdentifier(request)
                logger.info("Submitting activation request...")
                OSSystemExtensionManager.shared.submitRequest(request)
            }

            installState = .installed
            logger.info("Extension installed successfully")
            refreshStatusNow()
        } catch {
            activeOperationRequest = nil
            activeOperationRequestID = nil
            logger.error("Install threw error: \(error.localizedDescription, privacy: .public)")
            let diagnostics = runtimeDiagnosticsDescription()
            if let existingError = lastError, !existingError.isEmpty {
                if existingError.contains("Runtime bundle path:") {
                    lastError = existingError
                } else {
                    lastError = "\(existingError)\n\n\(diagnostics)"
                }
            } else {
                lastError = """
                Install failed: \(error.localizedDescription)

                \(diagnostics)
                """
            }
            installState = .failed
            throw error
        }
    }

    /// Uninstalls (deactivates) the camera extension.
    func uninstall() async throws {
        installState = .uninstalling
        lastError = nil
        activeOperationRequest = nil
        activeOperationRequestID = nil
        logger.info("Requesting extension deactivation...")

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            activationContinuation = continuation
            let request = OSSystemExtensionRequest.deactivationRequest(
                forExtensionWithIdentifier: ParvitarConstants.extensionBundleID,
                queue: .main
            )
            request.delegate = self
            activeOperationRequest = request
            activeOperationRequestID = ObjectIdentifier(request)
            OSSystemExtensionManager.shared.submitRequest(request)
        }

        installState = .uninstalled
        logger.info("Extension uninstalled successfully")
        refreshStatusNow()
    }

    func refreshStatusNow() {
        guard activeStatusRequest == nil, installState != .installing, installState != .uninstalling else {
            return
        }

        let request = OSSystemExtensionRequest.propertiesRequest(
            forExtensionWithIdentifier: ParvitarConstants.extensionBundleID,
            queue: .main
        )
        request.delegate = self
        activeStatusRequest = request
        activeStatusRequestID = ObjectIdentifier(request)
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    private func startStatusPolling() {
        statusPollTask?.cancel()
        statusPollTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            refreshStatusNow()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                refreshStatusNow()
            }
        }
    }

    func updateState(from properties: [ExtensionPropertiesSnapshot]) {
        guard installState != .installing, installState != .uninstalling else {
            return
        }
        hasResolvedStatus = true

        guard let property = properties.first(where: { $0.bundleIdentifier == ParvitarConstants.extensionBundleID }) else {
            installedBundleVersion = nil
            installedBundleShortVersion = nil
            installedExtensionVersion = "Not installed"
            updateVersionSanityStatus()
            if installState != .failed {
                installState = .uninstalled
            }
            return
        }

        installedBundleVersion = property.bundleVersion
        installedBundleShortVersion = property.bundleShortVersion
        installedExtensionVersion = Self.formattedVersion(
            shortVersion: property.bundleShortVersion,
            bundleVersion: property.bundleVersion
        )
        updateVersionSanityStatus()

        if property.isUninstalling {
            installState = .uninstalling
        } else if property.isAwaitingUserApproval {
            installState = .awaitingApproval
        } else if property.isEnabled {
            installState = .installed
        } else {
            installState = .unknown
        }
    }
}
