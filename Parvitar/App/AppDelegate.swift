// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import os

/// Application delegate for lifecycle management and system extension coordination.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "AppDelegate"
    )

    func applicationDidFinishLaunching(_: Notification) {
        logger.info("Parvitar launched")
    }

    func applicationWillTerminate(_: Notification) {
        logger.info("Parvitar terminating")
        ParvitarNotification.post(ParvitarNotification.stopStreaming)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false // Keep running in menu bar
    }
}
