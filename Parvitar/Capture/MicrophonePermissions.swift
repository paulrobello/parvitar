// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AVFoundation
import Foundation
import os

/// Helper for managing microphone access permissions.
@MainActor
final class MicrophonePermissions {
    private static let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "MicrophonePermissions"
    )

    /// Current microphone authorization status.
    static var status: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    /// Requests microphone access if not already granted.
    /// Returns true if access is granted, false otherwise.
    static func requestAccess() async -> Bool {
        let status = self.status
        logger.info("Current microphone status: \(String(describing: status))")

        switch status {
        case .authorized:
            return true
        case .notDetermined:
            logger.info("Requesting microphone access...")
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            logger.warning("Microphone access denied or restricted")
            return false
        @unknown default:
            return false
        }
    }
}
