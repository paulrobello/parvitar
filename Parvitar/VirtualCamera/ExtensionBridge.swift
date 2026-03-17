// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import os

/// Bridges communication between the main app and the camera extension via Darwin notifications.
@MainActor
final class ExtensionBridge: ObservableObject {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ExtensionBridge"
    )

    @Published var isExtensionReady = false
    @Published var hasConnectedClient = false

    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    init() {
        setupObservers()
    }

    func removeObservers() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    private func setupObservers() {
        observers.append(
            ParvitarNotification.observe(ParvitarNotification.extensionReady) { [weak self] in
                Task { @MainActor in
                    self?.isExtensionReady = true
                    self?.logger.info("Extension reports ready")
                }
            }
        )

        observers.append(
            ParvitarNotification.observe(ParvitarNotification.clientConnected) { [weak self] in
                Task { @MainActor in
                    self?.hasConnectedClient = true
                    self?.logger.info("Client connected to virtual camera")
                }
            }
        )

        observers.append(
            ParvitarNotification.observe(ParvitarNotification.clientDisconnected) { [weak self] in
                Task { @MainActor in
                    self?.hasConnectedClient = false
                    self?.logger.info("Client disconnected from virtual camera")
                }
            }
        )
    }

    /// Tells the extension to start accepting and serving frames.
    func startStreaming() {
        ParvitarNotification.post(ParvitarNotification.startStreaming)
        logger.info("Sent start streaming notification")
    }

    /// Tells the extension to stop serving frames.
    func stopStreaming() {
        ParvitarNotification.post(ParvitarNotification.stopStreaming)
        logger.info("Sent stop streaming notification")
    }
}
