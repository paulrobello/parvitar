// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Darwin notification names for IPC between the main app and camera extension.
///
/// Darwin notifications are lightweight cross-process signals. They carry no payload;
/// use App Group UserDefaults for data exchange.
enum ParvitarNotification {
    private static let registrationLock = NSLock()
    private nonisolated(unsafe) static var registeredDarwinObservers: Set<String> = []

    /// Sent by the main app to signal the extension to start streaming.
    static let startStreaming = "dev.probello.parvitar.startStreaming"

    /// Sent by the main app to signal the extension to stop streaming.
    static let stopStreaming = "dev.probello.parvitar.stopStreaming"

    /// Sent by the extension to signal the app that it is ready for frames.
    static let extensionReady = "dev.probello.parvitar.extensionReady"

    /// Sent by the extension when a client (e.g., Teams) connects.
    static let clientConnected = "dev.probello.parvitar.clientConnected"

    /// Sent by the extension when all clients disconnect.
    static let clientDisconnected = "dev.probello.parvitar.clientDisconnected"

    /// Sent by the main app when virtual camera fallback configuration changes.
    static let fallbackConfigChanged = "dev.probello.parvitar.fallbackConfigChanged"

    /// Sent by the main app when virtual camera output profile changes.
    static let outputProfileChanged = "dev.probello.parvitar.outputProfileChanged"

    /// Posts a Darwin notification with the given name.
    static func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }

    /// Observes a Darwin notification. Returns an opaque token for removal.
    @discardableResult
    static func observe(_ name: String, callback: @escaping () -> Void) -> NSObjectProtocol {
        let center = NotificationCenter.default
        let darwinCenter = CFNotificationCenterGetDarwinNotifyCenter()

        // Use a local notification name to bridge Darwin → Foundation
        let localName = Notification.Name("darwin.\(name)")

        registrationLock.lock()
        let shouldRegisterDarwinObserver = !registeredDarwinObservers.contains(name)
        if shouldRegisterDarwinObserver {
            registeredDarwinObservers.insert(name)
        }
        registrationLock.unlock()

        if shouldRegisterDarwinObserver {
            CFNotificationCenterAddObserver(
                darwinCenter,
                nil,
                { _, _, notificationName, _, _ in
                    guard let cfName = notificationName else { return }
                    let localName = Notification.Name("darwin.\(cfName.rawValue as String)")
                    NotificationCenter.default.post(name: localName, object: nil)
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }

        return center.addObserver(forName: localName, object: nil, queue: .main) { _ in
            callback()
        }
    }
}
