// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

extension AppState {
    /// Resets all tuning to defaults.
    func resetTuning() {
        headSensitivity = 0.5
        expressionSensitivity = 2.0
        smoothingAmount = 0.8
        eyeSmoothing = 0.45
        mouthSmoothing = 0.10
        handSmoothing = 0.1
        proceduralPupilDeadband = 0.04
        proceduralPupilSmoothing = 0.84
        mouthHeightOffset = -0.1
        audioMouthSensitivity = 4.6
        pixelHeadTiltSensitivity = 4.0
        pixelEyeBlinkSensitivity = 1.0
        pixelMouthSensitivity = 0.5
        pixelEyeGazeSensitivity = 1.5
    }

    /// Resets camera to default position.
    func resetCamera() {
        cameraZoom = 1.2
        cameraOrbit = 0.0
        cameraHeightOffset = 0.0
    }

    /// Resets procedural hand calibration to identity mapping.
    func resetProceduralHandCalibration() {
        proceduralHandCalibrationScaleX = 1.0
        proceduralHandCalibrationScaleY = 1.0
        proceduralHandCalibrationOffsetX = 0.0
        proceduralHandCalibrationOffsetY = 0.0
        proceduralHandCalibrationTopCaptured = false
        proceduralHandCalibrationLeftCaptured = false
        proceduralHandCalibrationRightCaptured = false
        proceduralHandCalibrationBottomCaptured = false
        proceduralHandCalibrationConfidence = 0.0
    }

    /// Marks a stored calibration state for a specific point.
    func setProceduralHandCalibrationCaptured(_ point: ProceduralHandCalibrationPoint, captured: Bool) {
        switch point {
        case .top:
            proceduralHandCalibrationTopCaptured = captured
        case .left:
            proceduralHandCalibrationLeftCaptured = captured
        case .right:
            proceduralHandCalibrationRightCaptured = captured
        case .chin:
            proceduralHandCalibrationBottomCaptured = captured
        }
    }

    /// Returns whether a calibration point has a stored captured state.
    func hasStoredProceduralHandCalibration(_ point: ProceduralHandCalibrationPoint) -> Bool {
        switch point {
        case .top:
            proceduralHandCalibrationTopCaptured
        case .left:
            proceduralHandCalibrationLeftCaptured
        case .right:
            proceduralHandCalibrationRightCaptured
        case .chin:
            proceduralHandCalibrationBottomCaptured
        }
    }
}
