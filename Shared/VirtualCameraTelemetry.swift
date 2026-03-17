// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Snapshot of virtual camera telemetry shared between the app and extension.
struct VirtualCameraTelemetrySnapshot: Sendable {
    var appFramesAttempted: UInt64
    var appFramesSent: UInt64
    var appQueueFullDrops: UInt64
    var appEnqueueErrors: UInt64
    var appAdaptiveStride: UInt64
    var extensionConsumeErrors: UInt64
    var extensionFallbackBarsFrames: UInt64
    var extensionFallbackImageFrames: UInt64
}

/// App-group backed telemetry store for virtual camera health counters.
enum VirtualCameraTelemetry {
    private enum Keys {
        static let appFramesAttempted = "parvitar.telemetry.appFramesAttempted"
        static let appFramesSent = "parvitar.telemetry.appFramesSent"
        static let appQueueFullDrops = "parvitar.telemetry.appQueueFullDrops"
        static let appEnqueueErrors = "parvitar.telemetry.appEnqueueErrors"
        static let appAdaptiveStride = "parvitar.telemetry.appAdaptiveStride"
        static let extensionConsumeErrors = "parvitar.telemetry.extensionConsumeErrors"
        static let extensionFallbackBarsFrames = "parvitar.telemetry.extensionFallbackBarsFrames"
        static let extensionFallbackImageFrames = "parvitar.telemetry.extensionFallbackImageFrames"
    }

    static func load() -> VirtualCameraTelemetrySnapshot {
        let defaults = sharedDefaults
        return VirtualCameraTelemetrySnapshot(
            appFramesAttempted: uint64(defaults, key: Keys.appFramesAttempted),
            appFramesSent: uint64(defaults, key: Keys.appFramesSent),
            appQueueFullDrops: uint64(defaults, key: Keys.appQueueFullDrops),
            appEnqueueErrors: uint64(defaults, key: Keys.appEnqueueErrors),
            appAdaptiveStride: max(uint64(defaults, key: Keys.appAdaptiveStride), 1),
            extensionConsumeErrors: uint64(defaults, key: Keys.extensionConsumeErrors),
            extensionFallbackBarsFrames: uint64(defaults, key: Keys.extensionFallbackBarsFrames),
            extensionFallbackImageFrames: uint64(defaults, key: Keys.extensionFallbackImageFrames)
        )
    }

    static func updateAppSinkStats(
        attempted: UInt64,
        sent: UInt64,
        queueDrops: UInt64,
        enqueueErrors: UInt64,
        adaptiveStride: UInt64
    ) {
        let defaults = sharedDefaults
        defaults?.set(attempted, forKey: Keys.appFramesAttempted)
        defaults?.set(sent, forKey: Keys.appFramesSent)
        defaults?.set(queueDrops, forKey: Keys.appQueueFullDrops)
        defaults?.set(enqueueErrors, forKey: Keys.appEnqueueErrors)
        defaults?.set(max(adaptiveStride, 1), forKey: Keys.appAdaptiveStride)
    }

    static func updateExtensionConsumeErrors(_ count: UInt64) {
        sharedDefaults?.set(count, forKey: Keys.extensionConsumeErrors)
    }

    static func updateExtensionFallbackStats(bars: UInt64, image: UInt64) {
        let defaults = sharedDefaults
        defaults?.set(bars, forKey: Keys.extensionFallbackBarsFrames)
        defaults?.set(image, forKey: Keys.extensionFallbackImageFrames)
    }

    static func resetAll() {
        let defaults = sharedDefaults
        defaults?.removeObject(forKey: Keys.appFramesAttempted)
        defaults?.removeObject(forKey: Keys.appFramesSent)
        defaults?.removeObject(forKey: Keys.appQueueFullDrops)
        defaults?.removeObject(forKey: Keys.appEnqueueErrors)
        defaults?.removeObject(forKey: Keys.appAdaptiveStride)
        defaults?.removeObject(forKey: Keys.extensionConsumeErrors)
        defaults?.removeObject(forKey: Keys.extensionFallbackBarsFrames)
        defaults?.removeObject(forKey: Keys.extensionFallbackImageFrames)
    }

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: ParvitarConstants.appGroupID) ?? UserDefaults.standard
    }

    private static func uint64(_ defaults: UserDefaults?, key: String) -> UInt64 {
        if let number = defaults?.object(forKey: key) as? NSNumber {
            return number.uint64Value
        }
        return 0
    }
}
