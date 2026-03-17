// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import ServiceManagement

extension AppState {
    func persistColor(_ color: NSColor, forKey key: String) {
        guard let colorData = try? NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true) else {
            return
        }
        defaults.set(colorData, forKey: key)
    }

    private func loadColor(forKey key: String) -> NSColor? {
        guard let colorData = defaults.data(forKey: key) else {
            return nil
        }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: colorData)
    }

    private func restoreColor(forKey key: String, to keyPath: ReferenceWritableKeyPath<AppState, NSColor>) {
        guard let color = loadColor(forKey: key) else {
            return
        }
        self[keyPath: keyPath] = color
    }

    private func restoreProceduralColors() {
        let colorMappings: [(String, ReferenceWritableKeyPath<AppState, NSColor>)] = [
            (Keys.proceduralColor, \.proceduralColor),
            (Keys.proceduralHandColor, \.proceduralHandColor),
            (Keys.proceduralHeadFillColor, \.proceduralHeadFillColor),
            (Keys.proceduralEyeBackgroundColor, \.proceduralEyeBackgroundColor),
            (Keys.proceduralEyePupilColor, \.proceduralEyePupilColor),
            (Keys.proceduralEyeStrokeColor, \.proceduralEyeStrokeColor),
            (Keys.proceduralHairColor, \.proceduralHairColor),
            (Keys.proceduralMouthColor, \.proceduralMouthColor),
            (Keys.proceduralMouthFillColor, \.proceduralMouthFillColor),
            (Keys.proceduralNecktieColor, \.proceduralNecktieColor),
            (Keys.proceduralAntennaColor, \.proceduralAntennaColor),
            (Keys.proceduralGlassesColor, \.proceduralGlassesColor),
            (Keys.proceduralGlassesFillColor, \.proceduralGlassesFillColor),
            (Keys.proceduralEarringsColor, \.proceduralEarringsColor),
            (Keys.proceduralNecklaceColor, \.proceduralNecklaceColor),
            (Keys.proceduralBeanieColor, \.proceduralBeanieColor),
            (Keys.proceduralDHHeadphoneColor, \.proceduralDHHeadphoneColor)
        ]

        for (key, keyPath) in colorMappings {
            restoreColor(forKey: key, to: keyPath)
        }
    }

    private func restoreBool(forKey key: String, to keyPath: ReferenceWritableKeyPath<AppState, Bool>) {
        guard defaults.object(forKey: key) != nil else {
            return
        }
        self[keyPath: keyPath] = defaults.bool(forKey: key)
    }

    private func restoreDouble(forKey key: String, to keyPath: ReferenceWritableKeyPath<AppState, Double>) {
        guard defaults.object(forKey: key) != nil else {
            return
        }
        self[keyPath: keyPath] = defaults.double(forKey: key)
    }

    private func restoreEnum<Value: RawRepresentable>(
        forKey key: String,
        to keyPath: ReferenceWritableKeyPath<AppState, Value>
    )
        where Value.RawValue == String {
        guard let raw = defaults.string(forKey: key),
              let value = Value(rawValue: raw)
        else {
            return
        }
        self[keyPath: keyPath] = value
    }

    func loadPersistedSettings() {
        loadGeneralSettings()
        loadPixelSettings()
        loadProceduralSettings()
        loadCalibrationSettings()
        restoreBool(forKey: Keys.autoStartPipeline, to: \.autoStartPipeline)

        // Sync launch-at-login state from the system (no didSet trigger needed)
        launchAtLogin = SMAppService.mainApp.status == .enabled

        logger.info(
            "Loaded persisted settings — mirror=\(self.useMirrorMode), glasses=\(self.useGlassesMode), headSens=\(self.headSensitivity)"
        )
        logger.info(
            "Loaded persisted tuning — exprSens=\(self.expressionSensitivity), smooth=\(self.smoothingAmount)"
        )
    }

    private func loadGeneralSettings() {
        // Restore avatar URL from security-scoped bookmark
        if let bookmarkData = defaults.data(forKey: Keys.avatarModelBookmark) {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                // Activate the security scope so the file is accessible
                _ = url.startAccessingSecurityScopedResource()
                avatarModelURL = url
                if isStale {
                    // Re-save bookmark if stale
                    saveAvatarBookmark(for: url)
                }
            }
        } else if let urlString = defaults.string(forKey: Keys.avatarModelURL) {
            // Legacy fallback: migrate from plain URL string
            avatarModelURL = URL(string: urlString)
        }
        selectedCameraID = defaults.string(forKey: Keys.selectedCameraID)
        selectedAudioDeviceID = defaults.string(forKey: Keys.selectedAudioDeviceID)
        restoreBool(forKey: Keys.useCameraFillLight, to: \.useCameraFillLight)
        restoreBool(forKey: Keys.showBlendshapeDebug, to: \.showBlendshapeDebug)
        restoreBool(forKey: Keys.showHandTrackingOverlay, to: \.showHandTrackingOverlay)
        restoreBool(forKey: Keys.useMockTracker, to: \.useMockTracker)

        // Migrate from old useMockRenderer bool -> rendererType enum
        if let rawType = defaults.string(forKey: Keys.rendererType),
           let type = RendererType(rawValue: rawType) {
            rendererType = type
        } else if defaults.object(forKey: Keys.useMockRenderer) != nil,
                  defaults.bool(forKey: Keys.useMockRenderer) {
            rendererType = .mock
        }
        restoreBool(forKey: Keys.useMirrorMode, to: \.useMirrorMode)
        restoreBool(forKey: Keys.isHandTrackingEnabled, to: \.isHandTrackingEnabled)
        restoreBool(forKey: Keys.useGlassesMode, to: \.useGlassesMode)
        restoreBool(forKey: Keys.useSymmetricBlink, to: \.useSymmetricBlink)
        restoreBool(forKey: Keys.useTrackingStabilization, to: \.useTrackingStabilization)
        restoreBool(forKey: Keys.useArtificialBlink, to: \.useArtificialBlink)
        restoreBool(forKey: Keys.useAudioDrivenMouth, to: \.useAudioDrivenMouth)
        restoreBool(forKey: Keys.useAudioMouthFallback, to: \.useAudioMouthFallback)
        restoreDouble(forKey: Keys.audioMouthSensitivity, to: \.audioMouthSensitivity)
        restoreBool(forKey: Keys.useRealCameraPassthrough, to: \.useRealCameraPassthrough)
        restoreDouble(forKey: Keys.headSensitivity, to: \.headSensitivity)
        restoreDouble(forKey: Keys.expressionSensitivity, to: \.expressionSensitivity)
        restoreDouble(forKey: Keys.smoothingAmount, to: \.smoothingAmount)
        restoreDouble(forKey: Keys.eyeSmoothing, to: \.eyeSmoothing)
        restoreDouble(forKey: Keys.mouthSmoothing, to: \.mouthSmoothing)
        restoreDouble(forKey: Keys.handSmoothing, to: \.handSmoothing)
        restoreDouble(forKey: Keys.proceduralPupilDeadband, to: \.proceduralPupilDeadband)
        restoreDouble(forKey: Keys.proceduralPupilSmoothing, to: \.proceduralPupilSmoothing)
        restoreDouble(forKey: Keys.mouthHeightOffset, to: \.mouthHeightOffset)
        restoreDouble(forKey: Keys.cameraZoom, to: \.cameraZoom)
        restoreDouble(forKey: Keys.cameraOrbit, to: \.cameraOrbit)
        restoreDouble(forKey: Keys.cameraHeightOffset, to: \.cameraHeightOffset)
        restoreEnum(forKey: Keys.backgroundMode, to: \.backgroundMode)
        restoreBool(forKey: Keys.useGreenScreen, to: \.useGreenScreen)
    }

    private func loadPixelSettings() {
        restoreDouble(forKey: Keys.pixelHeadTiltSensitivity, to: \.pixelHeadTiltSensitivity)
        restoreDouble(forKey: Keys.pixelEyeBlinkSensitivity, to: \.pixelEyeBlinkSensitivity)
        restoreDouble(forKey: Keys.pixelMouthSensitivity, to: \.pixelMouthSensitivity)
        restoreDouble(forKey: Keys.pixelEyeGazeSensitivity, to: \.pixelEyeGazeSensitivity)
        restoreBool(forKey: Keys.pixelManualOverride, to: \.pixelManualOverride)
        restoreEnum(forKey: Keys.pixelManualHeadTilt, to: \.pixelManualHeadTilt)
        restoreEnum(forKey: Keys.pixelManualEyes, to: \.pixelManualEyes)
        restoreEnum(forKey: Keys.pixelManualMouth, to: \.pixelManualMouth)
        restoreEnum(forKey: Keys.pixelManualExpression, to: \.pixelManualExpression)
    }

    private func loadProceduralSettings() {
        restoreEnum(forKey: Keys.proceduralStyle, to: \.proceduralStyle)
        restoreEnum(forKey: Keys.proceduralDrawingStyle, to: \.proceduralDrawingStyle)
        restoreEnum(forKey: Keys.proceduralHandStyle, to: \.proceduralHandStyle)

        restoreProceduralColors()

        restoreDouble(forKey: Keys.proceduralEyeSize, to: \.proceduralEyeSize)
        restoreDouble(forKey: Keys.proceduralPupilSize, to: \.proceduralPupilSize)
        restoreDouble(forKey: Keys.proceduralHandSize, to: \.proceduralHandSize)
        restoreDouble(forKey: Keys.proceduralArmThickness, to: \.proceduralArmThickness)
        restoreDouble(forKey: Keys.proceduralHeadlineThickness, to: \.proceduralHeadlineThickness)
        restoreDouble(forKey: Keys.proceduralEyeStrokeThickness, to: \.proceduralEyeStrokeThickness)
        restoreBool(forKey: Keys.proceduralUseBinaryEyes, to: \.proceduralUseBinaryEyes)
        restoreDouble(forKey: Keys.proceduralMouthSize, to: \.proceduralMouthSize)
        restoreDouble(forKey: Keys.proceduralMouthWidth, to: \.proceduralMouthWidth)
        restoreDouble(forKey: Keys.proceduralMouthHeight, to: \.proceduralMouthHeight)
        restoreEnum(forKey: Keys.proceduralHairStyle, to: \.proceduralHairStyle)
        restoreBool(forKey: Keys.proceduralFillSpikeHair, to: \.proceduralFillSpikeHair)
        restoreBool(forKey: Keys.proceduralShowNecktie, to: \.proceduralShowNecktie)
        restoreBool(forKey: Keys.proceduralShowAntennae, to: \.proceduralShowAntennae)
        restoreBool(forKey: Keys.proceduralShowGlasses, to: \.proceduralShowGlasses)
        restoreBool(forKey: Keys.proceduralShowEarrings, to: \.proceduralShowEarrings)
        restoreBool(forKey: Keys.proceduralShowNecklace, to: \.proceduralShowNecklace)
        restoreBool(forKey: Keys.proceduralShowBeanie, to: \.proceduralShowBeanie)
        restoreBool(forKey: Keys.proceduralShowDHHeadphones, to: \.proceduralShowDHHeadphones)
        restoreBool(forKey: Keys.proceduralShowDHHeadphoneMic, to: \.proceduralShowDHHeadphoneMic)
        loadProceduralAvatarPresets()
    }

    private func loadCalibrationSettings() {
        restoreDouble(forKey: Keys.proceduralHandCalibrationScaleX, to: \.proceduralHandCalibrationScaleX)
        restoreDouble(forKey: Keys.proceduralHandCalibrationScaleY, to: \.proceduralHandCalibrationScaleY)
        restoreDouble(forKey: Keys.proceduralHandCalibrationOffsetX, to: \.proceduralHandCalibrationOffsetX)
        restoreDouble(forKey: Keys.proceduralHandCalibrationOffsetY, to: \.proceduralHandCalibrationOffsetY)
        restoreBool(forKey: Keys.proceduralHandCalibrationTopCaptured, to: \.proceduralHandCalibrationTopCaptured)
        restoreBool(forKey: Keys.proceduralHandCalibrationLeftCaptured, to: \.proceduralHandCalibrationLeftCaptured)
        restoreBool(forKey: Keys.proceduralHandCalibrationRightCaptured, to: \.proceduralHandCalibrationRightCaptured)
        restoreBool(forKey: Keys.proceduralHandCalibrationBottomCaptured, to: \.proceduralHandCalibrationBottomCaptured)
        restoreDouble(forKey: Keys.proceduralHandCalibrationConfidence, to: \.proceduralHandCalibrationConfidence)

        let hasAnyCalibrationPointFlag =
            defaults.object(forKey: Keys.proceduralHandCalibrationTopCaptured) != nil ||
            defaults.object(forKey: Keys.proceduralHandCalibrationLeftCaptured) != nil ||
            defaults.object(forKey: Keys.proceduralHandCalibrationRightCaptured) != nil ||
            defaults.object(forKey: Keys.proceduralHandCalibrationBottomCaptured) != nil
        let hasAffineCalibration =
            abs(proceduralHandCalibrationScaleX - 1.0) > 0.0001 ||
            abs(proceduralHandCalibrationScaleY - 1.0) > 0.0001 ||
            abs(proceduralHandCalibrationOffsetX) > 0.0001 ||
            abs(proceduralHandCalibrationOffsetY) > 0.0001
        if !hasAnyCalibrationPointFlag, hasAffineCalibration {
            proceduralHandCalibrationTopCaptured = true
            proceduralHandCalibrationLeftCaptured = true
            proceduralHandCalibrationRightCaptured = true
            proceduralHandCalibrationBottomCaptured = true
            if defaults.object(forKey: Keys.proceduralHandCalibrationConfidence) == nil {
                proceduralHandCalibrationConfidence = 0.5
            }
        }
    }

    /// Clears the saved avatar bookmark, reverting to the bundled default.
    func clearAvatarBookmark() {
        // Release security scope if the current URL has one
        if let url = avatarModelURL {
            url.stopAccessingSecurityScopedResource()
        }
        avatarModelURL = nil
        defaults.removeObject(forKey: Keys.avatarModelBookmark)
        defaults.removeObject(forKey: Keys.avatarModelURL)
        logger.info("Cleared avatar bookmark — will use default")
    }

    /// Saves a security-scoped bookmark for the avatar file URL.
    func saveAvatarBookmark(for url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        do {
            let bookmarkData = try url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmarkData, forKey: Keys.avatarModelBookmark)
            avatarModelURL = url
            logger.info("Saved avatar bookmark: \(url.lastPathComponent)")
        } catch {
            logger.error("Failed to create bookmark: \(error.localizedDescription)")
            // Fall back to plain URL storage
            defaults.set(url.absoluteString, forKey: Keys.avatarModelURL)
            avatarModelURL = url
        }
    }

    private func loadProceduralAvatarPresets() {
        guard let data = defaults.data(forKey: Keys.proceduralAvatarPresets) else { return }
        do {
            let decoded = try JSONDecoder().decode([ProceduralAvatarPreset].self, from: data)
            proceduralAvatarPresets = decoded.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        } catch {
            logger.error("Failed to decode procedural presets: \(error.localizedDescription)")
            proceduralAvatarPresets = []
        }
    }

    func persistProceduralAvatarPresets() {
        do {
            let encoded = try JSONEncoder().encode(proceduralAvatarPresets)
            defaults.set(encoded, forKey: Keys.proceduralAvatarPresets)
        } catch {
            logger.error("Failed to encode procedural presets: \(error.localizedDescription)")
        }
    }
}
