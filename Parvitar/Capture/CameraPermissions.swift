// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AVFoundation
import Foundation
import os

/// Helpers for requesting and checking camera access permissions.
enum CameraPermissions {
    private static let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "CameraPermissions"
    )

    /// Current authorization status for camera access.
    static var status: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    /// Whether camera access is currently authorized.
    static var isAuthorized: Bool {
        status == .authorized
    }

    /// Requests camera access permission. Returns true if granted.
    static func requestAccess() async -> Bool {
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            if granted {
                logger.info("Camera access granted")
            } else {
                logger.warning("Camera access denied by user")
            }
            return granted
        case .denied, .restricted:
            logger.warning("Camera access denied or restricted")
            return false
        @unknown default:
            return false
        }
    }
}
