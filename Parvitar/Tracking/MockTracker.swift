// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreVideo
import Foundation
import QuartzCore

/// A mock face tracker that generates synthetic blendshape data using sine waves.
///
/// Useful for testing the avatar rendering pipeline without a camera.
@MainActor
final class MockTracker: @preconcurrency FaceTrackingEngine {
    let name = "Mock Tracker"
    var isHandTrackingEnabled = false
    private(set) var isRunning = false
    private(set) var latestData = BlendshapeData.empty
    var onTrackingUpdate: ((BlendshapeData) -> Void)?

    private var displayLink: Timer?
    private var startTime: TimeInterval = 0

    func start() throws {
        guard !isRunning else { return }
        isRunning = true
        startTime = CACurrentMediaTime()

        displayLink = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                let t = CACurrentMediaTime() - self.startTime
                let data = self.generateSyntheticData(time: t)
                self.latestData = data
                self.onTrackingUpdate?(data)
            }
        }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        isRunning = false
    }

    nonisolated func processFrame(_: CVPixelBuffer, timestamp: TimeInterval) -> BlendshapeData {
        generateSyntheticData(time: timestamp)
    }

    private nonisolated func generateSyntheticData(time: TimeInterval) -> BlendshapeData {
        var data = BlendshapeData.empty
        data.isFaceDetected = true
        data.timestamp = time

        // Generate smooth oscillating values for each blendshape
        for (index, blendshape) in Blendshape.allCases.enumerated() {
            let phase = Double(index) * 0.3
            let frequency = 0.5 + Double(index % 5) * 0.2
            let value = Float((sin(time * frequency + phase) + 1.0) / 2.0)
            data[blendshape] = value
        }

        // Head rotation: gentle nodding and turning
        data.headRotation.x = Float(sin(time * 0.8) * 0.15) // pitch
        data.headRotation.y = Float(sin(time * 0.5) * 0.25) // yaw
        data.headRotation.z = Float(sin(time * 0.3) * 0.05) // roll

        return data
    }
}
