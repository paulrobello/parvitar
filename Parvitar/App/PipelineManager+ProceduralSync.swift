// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation

@MainActor
extension PipelineManager {
    /// Applies the current procedural settings from app state to the active procedural renderer.
    func syncProceduralSettings(appState: AppState) {
        withProceduralRenderer { proceduralRenderer in
            configureProceduralRenderer(proceduralRenderer, from: appState)
        }
    }

    /// Updates procedural renderer style.
    func setProceduralStyle(_ style: ProceduralStyle) {
        updateProceduralRenderer(\.style, with: style)
    }

    /// Updates procedural renderer line drawing style.
    func setProceduralDrawingStyle(_ style: ProceduralDrawingStyle) {
        updateProceduralRenderer(\.drawingStyle, with: style)
    }

    /// Updates procedural renderer hand style.
    func setProceduralHandStyle(_ style: ProceduralHandStyle) {
        updateProceduralRenderer(\.handStyle, with: style)
    }

    /// Updates procedural renderer color.
    func setProceduralColor(_ color: NSColor) {
        updateProceduralRenderer(\.color, with: color)
    }

    /// Updates procedural renderer hand color.
    func setProceduralHandColor(_ color: NSColor) {
        updateProceduralRenderer(\.handColor, with: color)
    }

    /// Updates procedural renderer head fill color.
    func setProceduralHeadFillColor(_ color: NSColor) {
        updateProceduralRenderer(\.headFillColor, with: color)
    }

    /// Updates procedural renderer eye background color.
    func setProceduralEyeBackgroundColor(_ color: NSColor) {
        updateProceduralRenderer(\.eyeBackgroundColor, with: color)
    }

    /// Updates procedural renderer eye pupil color.
    func setProceduralEyePupilColor(_ color: NSColor) {
        updateProceduralRenderer(\.eyePupilColor, with: color)
    }

    /// Updates procedural renderer eye stroke color.
    func setProceduralEyeStrokeColor(_ color: NSColor) {
        updateProceduralRenderer(\.eyeStrokeColor, with: color)
    }

    /// Updates procedural renderer hair color.
    func setProceduralHairColor(_ color: NSColor) {
        updateProceduralRenderer(\.hairColor, with: color)
    }

    /// Updates procedural renderer mouth color.
    func setProceduralMouthColor(_ color: NSColor) {
        updateProceduralRenderer(\.mouthColor, with: color)
    }

    /// Updates procedural renderer mouth fill color.
    func setProceduralMouthFillColor(_ color: NSColor) {
        updateProceduralRenderer(\.mouthFillColor, with: color)
    }

    /// Updates procedural renderer necktie color.
    func setProceduralNecktieColor(_ color: NSColor) {
        updateProceduralRenderer(\.necktieColor, with: color)
    }

    /// Updates procedural renderer antenna color.
    func setProceduralAntennaColor(_ color: NSColor) {
        updateProceduralRenderer(\.antennaColor, with: color)
    }

    /// Updates procedural renderer glasses color.
    func setProceduralGlassesColor(_ color: NSColor) {
        updateProceduralRenderer(\.glassesColor, with: color)
    }

    /// Updates procedural renderer glasses fill color.
    func setProceduralGlassesFillColor(_ color: NSColor) {
        updateProceduralRenderer(\.glassesFillColor, with: color)
    }

    /// Updates procedural renderer earrings color.
    func setProceduralEarringsColor(_ color: NSColor) {
        updateProceduralRenderer(\.earringsColor, with: color)
    }

    /// Updates procedural renderer necklace color.
    func setProceduralNecklaceColor(_ color: NSColor) {
        updateProceduralRenderer(\.necklaceColor, with: color)
    }

    /// Updates procedural renderer beanie color.
    func setProceduralBeanieColor(_ color: NSColor) {
        updateProceduralRenderer(\.beanieColor, with: color)
    }

    /// Updates procedural renderer DH headphone color.
    func setProceduralDHHeadphoneColor(_ color: NSColor) {
        updateProceduralRenderer(\.dhHeadphoneColor, with: color)
    }

    /// Updates procedural renderer eye size.
    func setProceduralEyeSize(_ size: Double) {
        updateProceduralRenderer(\.eyeSizeMultiplier, with: CGFloat(size))
    }

    /// Updates procedural renderer pupil size.
    func setProceduralPupilSize(_ size: Double) {
        updateProceduralRenderer(\.pupilSizeMultiplier, with: CGFloat(size))
    }

    /// Updates procedural renderer hand size.
    func setProceduralHandSize(_ size: Double) {
        updateProceduralRenderer(\.handSizeMultiplier, with: CGFloat(size))
    }

    /// Updates procedural renderer arm thickness.
    func setProceduralArmThickness(_ thickness: Double) {
        updateProceduralRenderer(\.armThicknessMultiplier, with: CGFloat(thickness))
    }

    /// Updates procedural renderer headline thickness.
    func setProceduralHeadlineThickness(_ thickness: Double) {
        updateProceduralRenderer(\.headLineThicknessMultiplier, with: CGFloat(thickness))
    }

    /// Updates procedural renderer eye stroke thickness.
    func setProceduralEyeStrokeThickness(_ thickness: Double) {
        updateProceduralRenderer(\.eyeStrokeThicknessMultiplier, with: CGFloat(thickness))
    }

    /// Updates whether procedural eyes use legacy binary open/closed behavior.
    func setProceduralUseBinaryEyes(_ enabled: Bool) {
        updateProceduralRenderer(\.useBinaryEyeState, with: enabled)
    }

    /// Updates procedural renderer pupil deadband.
    func setProceduralPupilDeadband(_ value: Double) {
        updateProceduralRenderer(\.pupilGazeDeadband, with: CGFloat(value))
    }

    /// Updates procedural renderer pupil smoothing.
    func setProceduralPupilSmoothing(_ value: Double) {
        updateProceduralRenderer(\.pupilGazeSmoothing, with: CGFloat(value))
    }

    /// Updates procedural renderer mouth size.
    func setProceduralMouthSize(_ size: Double) {
        updateProceduralRenderer(\.mouthSizeMultiplier, with: CGFloat(size))
    }

    /// Updates procedural renderer mouth width.
    func setProceduralMouthWidth(_ width: Double) {
        updateProceduralRenderer(\.mouthWidthMultiplier, with: CGFloat(width))
    }

    /// Updates procedural renderer mouth height offset.
    func setProceduralMouthHeight(_ height: Double) {
        updateProceduralRenderer(\.mouthHeightOffset, with: CGFloat(height))
    }

    /// Updates procedural renderer hair style.
    func setProceduralHairStyle(_ style: ProceduralHairStyle) {
        updateProceduralRenderer(\.hairStyle, with: style)
    }

    /// Updates whether procedural spike hair is filled.
    func setProceduralFillSpikeHair(_ enabled: Bool) {
        updateProceduralRenderer(\.fillSpikeHair, with: enabled)
    }

    /// Updates procedural necktie visibility.
    func setProceduralShowNecktie(_ enabled: Bool) {
        updateProceduralRenderer(\.showNecktie, with: enabled)
    }

    /// Updates procedural antennae visibility.
    func setProceduralShowAntennae(_ enabled: Bool) {
        updateProceduralRenderer(\.showAntennae, with: enabled)
    }

    /// Updates procedural glasses visibility.
    func setProceduralShowGlasses(_ enabled: Bool) {
        updateProceduralRenderer(\.showGlasses, with: enabled)
    }

    /// Updates procedural earrings visibility.
    func setProceduralShowEarrings(_ enabled: Bool) {
        updateProceduralRenderer(\.showEarrings, with: enabled)
    }

    /// Updates procedural necklace visibility.
    func setProceduralShowNecklace(_ enabled: Bool) {
        updateProceduralRenderer(\.showNecklace, with: enabled)
    }

    /// Updates procedural beanie visibility.
    func setProceduralShowBeanie(_ enabled: Bool) {
        updateProceduralRenderer(\.showBeanie, with: enabled)
    }

    /// Updates procedural DH headphones visibility.
    func setProceduralShowDHHeadphones(_ enabled: Bool) {
        updateProceduralRenderer(\.showDHHeadphones, with: enabled)
    }

    /// Updates procedural DH headphone microphone visibility.
    func setProceduralShowDHHeadphoneMic(_ enabled: Bool) {
        updateProceduralRenderer(\.showDHHeadphoneMicrophone, with: enabled)
    }

    /// Captures a procedural hand-calibration point from current tracking data.
    @discardableResult
    func captureProceduralHandCalibrationPoint(
        _ point: ProceduralHandCalibrationPoint,
        appState: AppState,
        sampleCount: Int = 12
    ) -> Bool {
        var calibration: ProceduralHandCalibration?
        withProceduralRenderer { proceduralRenderer in
            guard proceduralRenderer.captureHandCalibrationPoint(point, sampleCount: sampleCount) else { return }
            calibration = proceduralRenderer.handCalibration
        }
        guard let calibration else { return false }

        appState.proceduralHandCalibrationScaleX = Double(calibration.scaleX)
        appState.proceduralHandCalibrationScaleY = Double(calibration.scaleY)
        appState.proceduralHandCalibrationOffsetX = Double(calibration.offsetX)
        appState.proceduralHandCalibrationOffsetY = Double(calibration.offsetY)
        appState.setProceduralHandCalibrationCaptured(point, captured: true)
        appState.proceduralHandCalibrationConfidence = 0.0
        return true
    }

    /// Resets procedural hand-calibration values to identity.
    func resetProceduralHandCalibration(appState: AppState) {
        appState.resetProceduralHandCalibration()
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.resetHandCalibration()
        }
    }

    /// Stores a confidence score for the current procedural hand calibration.
    func setProceduralHandCalibrationConfidence(_ confidence: Double, appState: AppState) {
        appState.proceduralHandCalibrationConfidence = max(0, min(1, confidence))
    }

    func configureProceduralRenderer(_ proceduralRenderer: ProceduralAvatarRenderer, from appState: AppState) {
        proceduralRenderer.mirrorMode = appState.useMirrorMode
        proceduralRenderer.style = appState.proceduralStyle
        proceduralRenderer.drawingStyle = appState.proceduralDrawingStyle
        proceduralRenderer.handStyle = appState.proceduralHandStyle
        proceduralRenderer.color = appState.proceduralColor
        proceduralRenderer.handColor = appState.proceduralHandColor
        proceduralRenderer.headFillColor = appState.proceduralHeadFillColor
        proceduralRenderer.eyeBackgroundColor = appState.proceduralEyeBackgroundColor
        proceduralRenderer.eyePupilColor = appState.proceduralEyePupilColor
        proceduralRenderer.eyeStrokeColor = appState.proceduralEyeStrokeColor
        proceduralRenderer.hairColor = appState.proceduralHairColor
        proceduralRenderer.mouthColor = appState.proceduralMouthColor
        proceduralRenderer.mouthFillColor = appState.proceduralMouthFillColor
        proceduralRenderer.necktieColor = appState.proceduralNecktieColor
        proceduralRenderer.antennaColor = appState.proceduralAntennaColor
        proceduralRenderer.glassesColor = appState.proceduralGlassesColor
        proceduralRenderer.glassesFillColor = appState.proceduralGlassesFillColor
        proceduralRenderer.earringsColor = appState.proceduralEarringsColor
        proceduralRenderer.necklaceColor = appState.proceduralNecklaceColor
        proceduralRenderer.beanieColor = appState.proceduralBeanieColor
        proceduralRenderer.dhHeadphoneColor = appState.proceduralDHHeadphoneColor
        proceduralRenderer.eyeSizeMultiplier = CGFloat(appState.proceduralEyeSize)
        proceduralRenderer.pupilSizeMultiplier = CGFloat(appState.proceduralPupilSize)
        proceduralRenderer.handSizeMultiplier = CGFloat(appState.proceduralHandSize)
        proceduralRenderer.armThicknessMultiplier = CGFloat(appState.proceduralArmThickness)
        proceduralRenderer.headLineThicknessMultiplier = CGFloat(appState.proceduralHeadlineThickness)
        proceduralRenderer.eyeStrokeThicknessMultiplier = CGFloat(appState.proceduralEyeStrokeThickness)
        proceduralRenderer.useBinaryEyeState = appState.proceduralUseBinaryEyes
        proceduralRenderer.pupilGazeDeadband = CGFloat(appState.proceduralPupilDeadband)
        proceduralRenderer.pupilGazeSmoothing = CGFloat(appState.proceduralPupilSmoothing)
        proceduralRenderer.mouthSizeMultiplier = CGFloat(appState.proceduralMouthSize)
        proceduralRenderer.mouthWidthMultiplier = CGFloat(appState.proceduralMouthWidth)
        proceduralRenderer.mouthHeightOffset = CGFloat(appState.proceduralMouthHeight)
        proceduralRenderer.expressionSensitivity = CGFloat(appState.expressionSensitivity)
        proceduralRenderer.hairStyle = appState.proceduralHairStyle
        proceduralRenderer.fillSpikeHair = appState.proceduralFillSpikeHair
        proceduralRenderer.cameraZoom = CGFloat(appState.cameraZoom)
        proceduralRenderer.cameraHeightOffset = CGFloat(appState.cameraHeightOffset)
        proceduralRenderer.showNecktie = appState.proceduralShowNecktie
        proceduralRenderer.showAntennae = appState.proceduralShowAntennae
        proceduralRenderer.showGlasses = appState.proceduralShowGlasses
        proceduralRenderer.showEarrings = appState.proceduralShowEarrings
        proceduralRenderer.showNecklace = appState.proceduralShowNecklace
        proceduralRenderer.showBeanie = appState.proceduralShowBeanie
        proceduralRenderer.showDHHeadphones = appState.proceduralShowDHHeadphones
        proceduralRenderer.showDHHeadphoneMicrophone = appState.proceduralShowDHHeadphoneMic
        proceduralRenderer.handCalibration = ProceduralHandCalibration(
            scaleX: CGFloat(appState.proceduralHandCalibrationScaleX),
            scaleY: CGFloat(appState.proceduralHandCalibrationScaleY),
            offsetX: CGFloat(appState.proceduralHandCalibrationOffsetX),
            offsetY: CGFloat(appState.proceduralHandCalibrationOffsetY)
        )
        proceduralRenderer.backgroundMode = appState.backgroundMode
        proceduralRenderer.backgroundColor = appState.backgroundColor
        proceduralRenderer.backgroundImageURL = appState.backgroundImageURL
    }
}
