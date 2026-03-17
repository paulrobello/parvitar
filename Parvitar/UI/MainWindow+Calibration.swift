// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import SwiftUI

extension MainWindow {
    func captureHandCalibration(point: ProceduralHandCalibrationPoint, label: String) {
        guard !isHandCalibrationInProgress else { return }
        guard !calibrationArcadeSession.isRunning else { return }
        isHandCalibrationInProgress = true

        Task {
            for count in stride(from: 3, through: 1, by: -1) {
                proceduralHandCalibrationStatus = "Capturing \(label) in \(count)... hold still."
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }

            let success = pipeline.captureProceduralHandCalibrationPoint(
                point,
                appState: appState,
                sampleCount: 12
            )
            proceduralHandCalibrationStatus = success
                ? "Captured \(label) (multi-sample)."
                : "Capture failed. Ensure face + at least one hand is visible."
            isHandCalibrationInProgress = false
        }
    }

    func toggleCalibrationArcade() {
        if calibrationArcadeSession.isRunning {
            stopCalibrationArcade()
        } else {
            startCalibrationArcade()
        }
    }

    func startCalibrationArcade() {
        guard !isHandCalibrationInProgress else { return }
        isHandCalibrationExpanded = true
        pipeline.resetProceduralHandCalibration(appState: appState)
        calibrationArcadeSession.start(at: Date.timeIntervalSinceReferenceDate)
        isHandCalibrationInProgress = true
        proceduralHandCalibrationStatus = "Guided calibration started. Follow targets in the preview."
    }

    func stopCalibrationArcade() {
        guard calibrationArcadeSession.isRunning else { return }
        calibrationArcadeSession.cancel()
        isHandCalibrationInProgress = false
        proceduralHandCalibrationStatus = "Calibration arcade stopped."
    }

    func tickCalibrationArcade(_ now: TimeInterval) {
        guard calibrationArcadeSession.isRunning else { return }
        let relativeWrist = CalibrationArcadeSession.relativeWristPosition(from: appState.latestBlendshapes)
        let event = calibrationArcadeSession.step(
            now: now,
            relativeWrist: relativeWrist,
            capturePoint: { point in
                pipeline.captureProceduralHandCalibrationPoint(
                    point,
                    appState: appState,
                    sampleCount: 1
                )
            }
        )

        if let capturedPoint = event.capturedPoint {
            if let nextPoint = calibrationArcadeSession.activePoint {
                proceduralHandCalibrationStatus =
                    "Captured \(capturedPoint.rawValue.lowercased()). " +
                    "Next: \(nextPoint.rawValue.lowercased())."
            } else {
                proceduralHandCalibrationStatus =
                    "Captured \(capturedPoint.rawValue.lowercased()) • score \(calibrationArcadeSession.totalScore)/100"
            }
        }

        if let failedPoint = event.captureFailedPoint {
            if calibrationArcadeSession.isRunning {
                let retriesLeft = calibrationArcadeSession.retriesRemainingForActivePoint
                proceduralHandCalibrationStatus =
                    "Capture failed at \(failedPoint.rawValue.lowercased()). " +
                    "Retries left: \(retriesLeft). Keep face and hand visible."
            } else {
                proceduralHandCalibrationStatus =
                    "Capture failed at \(failedPoint.rawValue.lowercased()). " +
                    "Calibration aborted after retry limit."
            }
        }

        guard let result = event.finishedResult else { return }
        isHandCalibrationInProgress = false

        if result.completedPoints.count == CalibrationArcadeSession.orderedPoints.count {
            pipeline.setProceduralHandCalibrationConfidence(result.confidence, appState: appState)
            let confidencePct = Int((result.confidence * 100).rounded())
            proceduralHandCalibrationStatus = "Arcade complete: \(result.totalScore)/100 (confidence \(confidencePct)%)."
        } else {
            pipeline.resetProceduralHandCalibration(appState: appState)
            if result.aborted {
                proceduralHandCalibrationStatus = "Arcade aborted after repeated capture failures. Calibration reset."
            } else if result.timedOut {
                proceduralHandCalibrationStatus = "Arcade timed out. Calibration reset."
            } else {
                proceduralHandCalibrationStatus = "Arcade incomplete. Calibration reset."
            }
        }
    }

    func calibrationButtonTint(for point: ProceduralHandCalibrationPoint) -> Color {
        appState.hasStoredProceduralHandCalibration(point) ? .green : .accentColor
    }
}
