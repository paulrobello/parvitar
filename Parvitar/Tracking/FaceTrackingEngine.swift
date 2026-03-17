// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreVideo
import Foundation

/// Protocol for face tracking engines that extract blendshapes from video frames.
///
/// Implementations include MediaPipe (primary), CoreML (fallback), and Vision (last resort).
protocol FaceTrackingEngine: AnyObject {
    /// Human-readable name of the tracking engine.
    var name: String { get }

    /// Whether the engine is currently running.
    var isRunning: Bool { get }

    /// The most recent tracking data.
    var latestData: BlendshapeData { get }

    /// Callback invoked on each frame with new tracking data.
    var onTrackingUpdate: ((BlendshapeData) -> Void)? { get set }

    /// Whether hand tracking is currently enabled.
    var isHandTrackingEnabled: Bool { get set }

    /// Starts the tracking engine.
    func start() throws

    /// Stops the tracking engine.
    func stop()

    /// Processes a single video frame and returns tracking data.
    func processFrame(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval) -> BlendshapeData
}
