// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import SystemExtensions

// MARK: - OSSystemExtensionRequestDelegate

extension ExtensionInstaller: OSSystemExtensionRequestDelegate {
    nonisolated func request(
        _: OSSystemExtensionRequest,
        actionForReplacingExtension _: OSSystemExtensionProperties,
        withExtension _: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        // Always replace with the new version
        .replace
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        let requestID = ObjectIdentifier(request)
        Task { @MainActor in
            guard requestID == activeOperationRequestID else {
                return
            }
            installState = .awaitingApproval
            lastError = nil
            logger.info("Extension requires user approval in System Settings > General > Login Items & Extensions > Camera Extensions")
        }
    }

    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        didFinishWithResult result: OSSystemExtensionRequest.Result
    ) {
        let requestID = ObjectIdentifier(request)
        Task { @MainActor in
            if requestID == activeStatusRequestID {
                activeStatusRequest = nil
                activeStatusRequestID = nil
                return
            }

            guard requestID == activeOperationRequestID else {
                return
            }

            switch result {
            case .completed:
                logger.info("Extension request completed")
                activationContinuation?.resume()
            case .willCompleteAfterReboot:
                logger.info("Extension will complete after reboot")
                activationContinuation?.resume()
            @unknown default:
                logger.warning("Unknown extension result: \(String(describing: result))")
                activationContinuation?.resume()
            }
            activationContinuation = nil
            activeOperationRequest = nil
            activeOperationRequestID = nil
            refreshStatusNow()
        }
    }

    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        didFailWithError error: Error
    ) {
        let requestID = ObjectIdentifier(request)
        Task { @MainActor in
            if requestID == activeStatusRequestID {
                activeStatusRequest = nil
                activeStatusRequestID = nil
                logger.debug("Status query failed: \(error.localizedDescription, privacy: .public)")
                return
            }

            guard requestID == activeOperationRequestID else {
                return
            }

            let nsError = error as NSError
            var message = "\(nsError.domain) (\(nsError.code)): \(nsError.localizedDescription)"

            // Provide helpful context for common errors
            if nsError.domain == "OSSystemExtensionErrorDomain", nsError.code == 4 {
                message += "\n\n\(runtimeDiagnosticsDescription())"

                // Code 4 usually means "not found" but can have multiple causes
                if !isRunningFromApplications() {
                    message += "\n\nFix: launch Parvitar from /Applications."
                    message += "\nRun `make run` to copy and launch the latest build from /Applications."
                } else {
                    message += "\n\nFix: ensure /Applications/Parvitar.app contains the latest"
                    message += "\nembedded extension and re-run `make run`."
                }
            }

            logger.error("Extension request failed — domain: \(nsError.domain, privacy: .public), code: \(nsError.code, privacy: .public)")
            logger.error("Extension request failure description: \(nsError.localizedDescription, privacy: .public)")
            lastError = message
            installState = .failed
            activationContinuation?.resume(throwing: error)
            activationContinuation = nil
            activeOperationRequest = nil
            activeOperationRequestID = nil
        }
    }

    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        foundProperties properties: [OSSystemExtensionProperties]
    ) {
        let requestID = ObjectIdentifier(request)
        let snapshots = properties.map {
            ExtensionPropertiesSnapshot(
                bundleIdentifier: $0.bundleIdentifier,
                bundleVersion: $0.bundleVersion,
                bundleShortVersion: $0.bundleShortVersion,
                isEnabled: $0.isEnabled,
                isAwaitingUserApproval: $0.isAwaitingUserApproval,
                isUninstalling: $0.isUninstalling
            )
        }

        Task { @MainActor in
            guard requestID == activeStatusRequestID else {
                return
            }
            activeStatusRequest = nil
            activeStatusRequestID = nil
            updateState(from: snapshots)
        }
    }
}
