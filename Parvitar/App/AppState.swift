// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Combine
import Foundation
import os
import QuartzCore
import ServiceManagement

/// Shared observable state for the application.
@MainActor
@Observable
final class AppState {
    let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "AppState"
    )

    let defaults: UserDefaults

    // MARK: - Pipeline State

    /// Whether the full pipeline (capture → tracking → rendering → output) is active.
    var isPipelineRunning = false

    /// Whether the camera extension is installed and ready.
    var isExtensionInstalled = false

    /// Whether a face is currently detected.
    var isFaceDetected = false

    /// Current frames per second.
    var currentFPS: Double = 0.0

    /// Total frames rendered.
    var totalFrames: UInt64 = 0

    // MARK: - Tracking Data

    /// Latest blendshape data from face tracking.
    var latestBlendshapes = BlendshapeData.empty

    // MARK: - Settings (Persisted)

    // MARK: Settings - General

    /// Path to the current VRM avatar model.
    var avatarModelURL: URL?

    /// Selected camera device ID.
    var selectedCameraID: String? {
        didSet { defaults.set(selectedCameraID, forKey: Keys.selectedCameraID) }
    }

    /// Whether camera fill light (torch) is enabled when supported by the camera.
    var useCameraFillLight: Bool = false {
        didSet { defaults.set(useCameraFillLight, forKey: Keys.useCameraFillLight) }
    }

    /// Selected audio input device ID.
    var selectedAudioDeviceID: String? {
        didSet { defaults.set(selectedAudioDeviceID, forKey: Keys.selectedAudioDeviceID) }
    }

    /// Whether to show the debug blendshape overlay.
    var showBlendshapeDebug: Bool = true {
        didSet { defaults.set(showBlendshapeDebug, forKey: Keys.showBlendshapeDebug) }
    }

    /// Whether to show hand-joint tracking lines over the preview.
    var showHandTrackingOverlay: Bool = false {
        didSet { defaults.set(showHandTrackingOverlay, forKey: Keys.showHandTrackingOverlay) }
    }

    /// Whether to use mock tracking data instead of real camera.
    var useMockTracker: Bool = false {
        didSet { defaults.set(useMockTracker, forKey: Keys.useMockTracker) }
    }

    /// Which renderer to use (VRM 3D, Pixel 2D, or test pattern).
    var rendererType: RendererType = .procedural {
        didSet { defaults.set(rendererType.rawValue, forKey: Keys.rendererType) }
    }

    /// Backward-compatible computed property for mock renderer state.
    var useMockRenderer: Bool {
        get { rendererType == .mock }
        set { rendererType = newValue ? .mock : .vrm }
    }

    /// URL to the sprite directory for the pixel renderer.
    var spriteDirectoryURL: URL?

    // MARK: Settings - Procedural Appearance

    /// Procedural renderer: selected style.
    var proceduralStyle: ProceduralStyle = .sketchHappy {
        didSet { defaults.set(proceduralStyle.rawValue, forKey: Keys.proceduralStyle) }
    }

    /// Procedural renderer: line rendering style.
    var proceduralDrawingStyle: ProceduralDrawingStyle = .sketch {
        didSet { defaults.set(proceduralDrawingStyle.rawValue, forKey: Keys.proceduralDrawingStyle) }
    }

    /// Procedural renderer: hand style.
    var proceduralHandStyle: ProceduralHandStyle = .cartoon {
        didSet { defaults.set(proceduralHandStyle.rawValue, forKey: Keys.proceduralHandStyle) }
    }

    /// Procedural renderer: stroke color.
    var proceduralColor: NSColor = .yellow {
        didSet { persistColor(proceduralColor, forKey: Keys.proceduralColor) }
    }

    /// Procedural renderer: hand/finger color.
    var proceduralHandColor: NSColor = .yellow {
        didSet { persistColor(proceduralHandColor, forKey: Keys.proceduralHandColor) }
    }

    /// Procedural renderer: head fill color (black by default).
    var proceduralHeadFillColor: NSColor = .black {
        didSet { persistColor(proceduralHeadFillColor, forKey: Keys.proceduralHeadFillColor) }
    }

    /// Procedural renderer: eye background color (transparent by default).
    var proceduralEyeBackgroundColor: NSColor = .init(
        calibratedRed: 0.82,
        green: 0.90,
        blue: 0.95,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralEyeBackgroundColor, forKey: Keys.proceduralEyeBackgroundColor) }
    }

    /// Procedural renderer: eye pupil color (yellow by default).
    var proceduralEyePupilColor: NSColor = .init(
        calibratedRed: 0.10,
        green: 0.18,
        blue: 0.95,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralEyePupilColor, forKey: Keys.proceduralEyePupilColor) }
    }

    /// Procedural renderer: eye stroke color.
    var proceduralEyeStrokeColor: NSColor = .yellow {
        didSet { persistColor(proceduralEyeStrokeColor, forKey: Keys.proceduralEyeStrokeColor) }
    }

    /// Procedural renderer: hair color (yellow by default).
    var proceduralHairColor: NSColor = .init(
        calibratedRed: 0.78,
        green: 0.47,
        blue: 0.00,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralHairColor, forKey: Keys.proceduralHairColor) }
    }

    /// Procedural renderer: mouth color (yellow by default).
    var proceduralMouthColor: NSColor = .yellow {
        didSet { persistColor(proceduralMouthColor, forKey: Keys.proceduralMouthColor) }
    }

    /// Procedural renderer: mouth fill color (black by default).
    var proceduralMouthFillColor: NSColor = .init(
        calibratedRed: 0.20,
        green: 0.02,
        blue: 0.00,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralMouthFillColor, forKey: Keys.proceduralMouthFillColor) }
    }

    /// Procedural renderer: necktie color.
    var proceduralNecktieColor: NSColor = .red {
        didSet { persistColor(proceduralNecktieColor, forKey: Keys.proceduralNecktieColor) }
    }

    /// Procedural renderer: antenna color.
    var proceduralAntennaColor: NSColor = .green {
        didSet { persistColor(proceduralAntennaColor, forKey: Keys.proceduralAntennaColor) }
    }

    /// Procedural renderer: glasses color.
    var proceduralGlassesColor: NSColor = .init(
        calibratedRed: 0.43,
        green: 0.40,
        blue: 0.00,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralGlassesColor, forKey: Keys.proceduralGlassesColor) }
    }

    /// Procedural renderer: glasses lens fill color (default transparent).
    var proceduralGlassesFillColor: NSColor = .clear {
        didSet { persistColor(proceduralGlassesFillColor, forKey: Keys.proceduralGlassesFillColor) }
    }

    /// Procedural renderer: earrings color.
    var proceduralEarringsColor: NSColor = .init(
        calibratedRed: 1.00,
        green: 0.54,
        blue: 0.00,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralEarringsColor, forKey: Keys.proceduralEarringsColor) }
    }

    /// Procedural renderer: necklace chain/medallion color.
    var proceduralNecklaceColor: NSColor = .init(
        calibratedRed: 0.93,
        green: 0.78,
        blue: 0.24,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralNecklaceColor, forKey: Keys.proceduralNecklaceColor) }
    }

    /// Procedural renderer: beanie hat color.
    var proceduralBeanieColor: NSColor = .init(
        calibratedRed: 0.20,
        green: 0.20,
        blue: 0.20,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralBeanieColor, forKey: Keys.proceduralBeanieColor) }
    }

    /// Procedural renderer: DH headphone color.
    var proceduralDHHeadphoneColor: NSColor = .init(
        calibratedRed: 0.10,
        green: 0.11,
        blue: 0.14,
        alpha: 1.0
    ) {
        didSet { persistColor(proceduralDHHeadphoneColor, forKey: Keys.proceduralDHHeadphoneColor) }
    }

    /// Procedural renderer: eye size multiplier (0.5 - 2.0).
    var proceduralEyeSize: Double = 3.5 {
        didSet { defaults.set(proceduralEyeSize, forKey: Keys.proceduralEyeSize) }
    }

    /// Procedural renderer: pupil size multiplier (0.5 - 3.0).
    var proceduralPupilSize: Double = 2.1 {
        didSet { defaults.set(proceduralPupilSize, forKey: Keys.proceduralPupilSize) }
    }

    /// Procedural renderer: hand size multiplier (0.5 - 2.5).
    var proceduralHandSize: Double = 1.0 {
        didSet { defaults.set(proceduralHandSize, forKey: Keys.proceduralHandSize) }
    }

    /// Procedural renderer: arm thickness multiplier (0.5 - 3.0).
    var proceduralArmThickness: Double = 2.0 {
        didSet { defaults.set(proceduralArmThickness, forKey: Keys.proceduralArmThickness) }
    }

    /// Procedural renderer: headline thickness multiplier (0.4 - 4.0).
    var proceduralHeadlineThickness: Double = 1.0 {
        didSet { defaults.set(proceduralHeadlineThickness, forKey: Keys.proceduralHeadlineThickness) }
    }

    /// Procedural renderer: eye stroke thickness multiplier (0.4 - 4.0).
    var proceduralEyeStrokeThickness: Double = 1.0 {
        didSet { defaults.set(proceduralEyeStrokeThickness, forKey: Keys.proceduralEyeStrokeThickness) }
    }

    /// Procedural renderer: use legacy binary eye state (fully open/closed).
    var proceduralUseBinaryEyes: Bool = false {
        didSet { defaults.set(proceduralUseBinaryEyes, forKey: Keys.proceduralUseBinaryEyes) }
    }

    /// Procedural renderer: mouth size multiplier (0.5 - 2.0).
    var proceduralMouthSize: Double = 1.5 {
        didSet { defaults.set(proceduralMouthSize, forKey: Keys.proceduralMouthSize) }
    }

    /// Procedural renderer: mouth width multiplier (0.5 - 3.0).
    var proceduralMouthWidth: Double = 1.5 {
        didSet { defaults.set(proceduralMouthWidth, forKey: Keys.proceduralMouthWidth) }
    }

    /// Procedural renderer: mouth vertical height offset (-1.0 to 1.0).
    /// Default shifted down by 0.1 (10%).
    var proceduralMouthHeight: Double = -0.15 {
        didSet { defaults.set(proceduralMouthHeight, forKey: Keys.proceduralMouthHeight) }
    }

    /// Procedural renderer: hair style.
    var proceduralHairStyle: ProceduralHairStyle = .spikes {
        didSet { defaults.set(proceduralHairStyle.rawValue, forKey: Keys.proceduralHairStyle) }
    }

    /// Procedural renderer: fill spike hair triangles.
    var proceduralFillSpikeHair: Bool = false {
        didSet { defaults.set(proceduralFillSpikeHair, forKey: Keys.proceduralFillSpikeHair) }
    }

    // MARK: Settings - Procedural Accessories

    /// Procedural renderer: whether to show a necktie.
    var proceduralShowNecktie: Bool = true {
        didSet { defaults.set(proceduralShowNecktie, forKey: Keys.proceduralShowNecktie) }
    }

    /// Procedural renderer: whether to show antennae.
    var proceduralShowAntennae: Bool = false {
        didSet { defaults.set(proceduralShowAntennae, forKey: Keys.proceduralShowAntennae) }
    }

    /// Procedural renderer: whether to show glasses.
    var proceduralShowGlasses: Bool = true {
        didSet { defaults.set(proceduralShowGlasses, forKey: Keys.proceduralShowGlasses) }
    }

    /// Procedural renderer: whether to show dangling earrings.
    var proceduralShowEarrings: Bool = false {
        didSet { defaults.set(proceduralShowEarrings, forKey: Keys.proceduralShowEarrings) }
    }

    /// Procedural renderer: whether to show a necklace.
    var proceduralShowNecklace: Bool = false {
        didSet { defaults.set(proceduralShowNecklace, forKey: Keys.proceduralShowNecklace) }
    }

    /// Procedural renderer: whether to show a beanie hat.
    var proceduralShowBeanie: Bool = false {
        didSet { defaults.set(proceduralShowBeanie, forKey: Keys.proceduralShowBeanie) }
    }

    /// Procedural renderer: whether to show DH headphones.
    var proceduralShowDHHeadphones: Bool = false {
        didSet { defaults.set(proceduralShowDHHeadphones, forKey: Keys.proceduralShowDHHeadphones) }
    }

    /// Procedural renderer: whether DH headphones include a boom microphone.
    var proceduralShowDHHeadphoneMic: Bool = false {
        didSet { defaults.set(proceduralShowDHHeadphoneMic, forKey: Keys.proceduralShowDHHeadphoneMic) }
    }

    /// Saved named procedural avatar presets for one-click recall.
    var proceduralAvatarPresets: [ProceduralAvatarPreset] = [] {
        didSet { persistProceduralAvatarPresets() }
    }

    // MARK: Settings - Procedural Hand Calibration

    /// Procedural hand calibration: X scale.
    var proceduralHandCalibrationScaleX: Double = 1.0 {
        didSet { defaults.set(proceduralHandCalibrationScaleX, forKey: Keys.proceduralHandCalibrationScaleX) }
    }

    /// Procedural hand calibration: Y scale.
    var proceduralHandCalibrationScaleY: Double = 1.0 {
        didSet { defaults.set(proceduralHandCalibrationScaleY, forKey: Keys.proceduralHandCalibrationScaleY) }
    }

    /// Procedural hand calibration: X offset (in face-radius units).
    var proceduralHandCalibrationOffsetX: Double = 0.0 {
        didSet { defaults.set(proceduralHandCalibrationOffsetX, forKey: Keys.proceduralHandCalibrationOffsetX) }
    }

    /// Procedural hand calibration: Y offset (in face-radius units).
    var proceduralHandCalibrationOffsetY: Double = 0.0 {
        didSet { defaults.set(proceduralHandCalibrationOffsetY, forKey: Keys.proceduralHandCalibrationOffsetY) }
    }

    /// Procedural hand calibration: top point captured.
    var proceduralHandCalibrationTopCaptured: Bool = false {
        didSet { defaults.set(proceduralHandCalibrationTopCaptured, forKey: Keys.proceduralHandCalibrationTopCaptured) }
    }

    /// Procedural hand calibration: left point captured.
    var proceduralHandCalibrationLeftCaptured: Bool = false {
        didSet { defaults.set(proceduralHandCalibrationLeftCaptured, forKey: Keys.proceduralHandCalibrationLeftCaptured) }
    }

    /// Procedural hand calibration: right point captured.
    var proceduralHandCalibrationRightCaptured: Bool = false {
        didSet { defaults.set(proceduralHandCalibrationRightCaptured, forKey: Keys.proceduralHandCalibrationRightCaptured) }
    }

    /// Procedural hand calibration: bottom/chin point captured.
    var proceduralHandCalibrationBottomCaptured: Bool = false {
        didSet { defaults.set(proceduralHandCalibrationBottomCaptured, forKey: Keys.proceduralHandCalibrationBottomCaptured) }
    }

    /// Procedural hand calibration confidence score (0.0 - 1.0).
    var proceduralHandCalibrationConfidence: Double = 0.0 {
        didSet { defaults.set(proceduralHandCalibrationConfidence, forKey: Keys.proceduralHandCalibrationConfidence) }
    }

    // MARK: Settings - Tracking and Pipeline Behavior

    /// Mirror mode — avatar mirrors your movements (like looking in a mirror).
    var useMirrorMode: Bool = true {
        didSet { defaults.set(useMirrorMode, forKey: Keys.useMirrorMode) }
    }

    /// Whether hand tracking is enabled.
    var isHandTrackingEnabled: Bool = true {
        didSet { defaults.set(isHandTrackingEnabled, forKey: Keys.isHandTrackingEnabled) }
    }

    /// Glasses mode — relaxes eye tracking thresholds for glasses wearers.
    var useGlassesMode: Bool = true {
        didSet { defaults.set(useGlassesMode, forKey: Keys.useGlassesMode) }
    }

    /// Symmetric blink — both eyes blink together using the average value.
    var useSymmetricBlink: Bool = true {
        didSet { defaults.set(useSymmetricBlink, forKey: Keys.useSymmetricBlink) }
    }

    /// Freeze avatar motion on sudden tracking glitches until stable frames resume.
    var useTrackingStabilization: Bool = true {
        didSet { defaults.set(useTrackingStabilization, forKey: Keys.useTrackingStabilization) }
    }

    /// Disable eye tracking and use periodic artificial blinks instead.
    var useArtificialBlink: Bool = false {
        didSet { defaults.set(useArtificialBlink, forKey: Keys.useArtificialBlink) }
    }

    /// Use microphone input to drive mouth movement.
    var useAudioDrivenMouth: Bool = false {
        didSet { defaults.set(useAudioDrivenMouth, forKey: Keys.useAudioDrivenMouth) }
    }

    /// Automatically enable audio-driven mouth if face tracking is lost.
    var useAudioMouthFallback: Bool = true {
        didSet { defaults.set(useAudioMouthFallback, forKey: Keys.useAudioMouthFallback) }
    }

    /// Sensitivity for audio-driven mouth (0.5 - 5.0).
    var audioMouthSensitivity: Double = 4.6 {
        didSet { defaults.set(audioMouthSensitivity, forKey: Keys.audioMouthSensitivity) }
    }

    /// When enabled, local preview shows physical camera feed.
    /// Virtual camera output still uses avatar/fallback frames only.
    var useRealCameraPassthrough: Bool = false {
        didSet { defaults.set(useRealCameraPassthrough, forKey: Keys.useRealCameraPassthrough) }
    }

    /// Whether the app launches automatically at login.
    var launchAtLogin: Bool = false {
        didSet {
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                    logger.info("Registered for launch at login")
                } else {
                    try SMAppService.mainApp.unregister()
                    logger.info("Unregistered from launch at login")
                }
            } catch {
                logger.error("Failed to update launch at login: \(error.localizedDescription)")
                // Revert without triggering didSet again
                let current = SMAppService.mainApp.status == .enabled
                if launchAtLogin != current {
                    launchAtLogin = current
                }
            }
        }
    }

    /// Whether to automatically start the pipeline on app launch.
    var autoStartPipeline: Bool = false {
        didSet { defaults.set(autoStartPipeline, forKey: Keys.autoStartPipeline) }
    }

    // MARK: - Tuning (Persisted)

    /// Head rotation sensitivity multiplier (0.5–5.0, default 0.5).
    /// Higher values make the avatar respond to smaller head movements.
    var headSensitivity: Double = 0.5 {
        didSet { defaults.set(headSensitivity, forKey: Keys.headSensitivity) }
    }

    /// Expression sensitivity multiplier (0.5–3.0, default 2.0).
    /// Higher values amplify facial expression blendshapes.
    var expressionSensitivity: Double = 2.0 {
        didSet { defaults.set(expressionSensitivity, forKey: Keys.expressionSensitivity) }
    }

    /// Smoothing amount for brows/cheeks/other (0.1–0.9, default 0.8).
    /// Higher values = smoother but laggier; lower = responsive but jittery.
    var smoothingAmount: Double = 0.8 {
        didSet { defaults.set(smoothingAmount, forKey: Keys.smoothingAmount) }
    }

    /// Eye smoothing (0.1–0.9, default 0.45).
    /// Higher than base to reduce jitter from blink/gaze noise.
    var eyeSmoothing: Double = 0.45 {
        didSet { defaults.set(eyeSmoothing, forKey: Keys.eyeSmoothing) }
    }

    /// Mouth smoothing (0.1–0.9, default 0.10).
    /// Lower than base for more responsive lip/jaw tracking.
    var mouthSmoothing: Double = 0.10 {
        didSet { defaults.set(mouthSmoothing, forKey: Keys.mouthSmoothing) }
    }

    /// Hand smoothing (0.1–0.9, default 0.1).
    var handSmoothing: Double = 0.1 {
        didSet { defaults.set(handSmoothing, forKey: Keys.handSmoothing) }
    }

    /// Procedural pupil deadband (0.0–0.3, default 0.04).
    /// Higher values ignore more tiny gaze noise.
    var proceduralPupilDeadband: Double = 0.04 {
        didSet { defaults.set(proceduralPupilDeadband, forKey: Keys.proceduralPupilDeadband) }
    }

    /// Procedural pupil smoothing (0.0–0.97, default 0.84).
    /// Higher values are steadier but less responsive.
    var proceduralPupilSmoothing: Double = 0.84 {
        didSet { defaults.set(proceduralPupilSmoothing, forKey: Keys.proceduralPupilSmoothing) }
    }

    /// Global mouth vertical height offset (-0.5 to 0.5, default -0.1).
    /// Used by Pixel and VRM renderers.
    var mouthHeightOffset: Double = -0.1 {
        didSet { defaults.set(mouthHeightOffset, forKey: Keys.mouthHeightOffset) }
    }

    // MARK: - Pixel Renderer Tuning (Persisted)

    /// Pixel renderer: head tilt sensitivity (0.5–10.0, default 4.0).
    var pixelHeadTiltSensitivity: Double = 4.0 {
        didSet { defaults.set(pixelHeadTiltSensitivity, forKey: Keys.pixelHeadTiltSensitivity) }
    }

    /// Pixel renderer: eye blink sensitivity (0.5–5.0, default 1.0).
    var pixelEyeBlinkSensitivity: Double = 1.0 {
        didSet { defaults.set(pixelEyeBlinkSensitivity, forKey: Keys.pixelEyeBlinkSensitivity) }
    }

    /// Pixel renderer: mouth open sensitivity (0.5–5.0, default 0.5).
    var pixelMouthSensitivity: Double = 0.5 {
        didSet { defaults.set(pixelMouthSensitivity, forKey: Keys.pixelMouthSensitivity) }
    }

    /// Pixel renderer: eye gaze (look left/right) sensitivity (0.5–5.0, default 1.5).
    var pixelEyeGazeSensitivity: Double = 1.5 {
        didSet { defaults.set(pixelEyeGazeSensitivity, forKey: Keys.pixelEyeGazeSensitivity) }
    }

    /// Pixel renderer: manual override mode.
    var pixelManualOverride: Bool = false {
        didSet { defaults.set(pixelManualOverride, forKey: Keys.pixelManualOverride) }
    }

    /// Pixel renderer: manual head tilt override.
    var pixelManualHeadTilt: PixelManualHeadTilt = .neutral {
        didSet { defaults.set(pixelManualHeadTilt.rawValue, forKey: Keys.pixelManualHeadTilt) }
    }

    /// Pixel renderer: manual eye state override.
    var pixelManualEyes: PixelManualEyes = .neutral {
        didSet { defaults.set(pixelManualEyes.rawValue, forKey: Keys.pixelManualEyes) }
    }

    /// Pixel renderer: manual mouth state override.
    var pixelManualMouth: PixelManualMouth = .neutral {
        didSet { defaults.set(pixelManualMouth.rawValue, forKey: Keys.pixelManualMouth) }
    }

    /// Pixel renderer: manual expression override.
    var pixelManualExpression: PixelManualExpression = .neutral {
        didSet { defaults.set(pixelManualExpression.rawValue, forKey: Keys.pixelManualExpression) }
    }

    // MARK: - Camera Settings (Persisted)

    /// Camera zoom multiplier (0.3–3.0, default 1.2).
    var cameraZoom: Double = 1.2 {
        didSet { defaults.set(cameraZoom, forKey: Keys.cameraZoom) }
    }

    /// Camera orbit angle in degrees (-180 to 180, default 0 = front).
    var cameraOrbit: Double = 0.0 {
        didSet { defaults.set(cameraOrbit, forKey: Keys.cameraOrbit) }
    }

    /// Camera vertical offset (-0.5 to 0.5, default 0).
    var cameraHeightOffset: Double = 0.0 {
        didSet { defaults.set(cameraHeightOffset, forKey: Keys.cameraHeightOffset) }
    }

    // MARK: - Background Settings (Persisted)

    /// Background mode for the avatar rendering.
    var backgroundMode: BackgroundMode = .solidColor {
        didSet { defaults.set(backgroundMode.rawValue, forKey: Keys.backgroundMode) }
    }

    /// Solid background color (RGBA).
    var backgroundColor: NSColor = .black

    /// Custom background image URL.
    var backgroundImageURL: URL?

    /// Whether to use green screen (chroma key) background.
    var useGreenScreen: Bool = false {
        didSet { defaults.set(useGreenScreen, forKey: Keys.useGreenScreen) }
    }

    // MARK: - FPS Tracking

    private var frameTimestamps: [TimeInterval] = []

    /// Records a frame timestamp and updates the FPS counter.
    func recordFrame() {
        let now = CACurrentMediaTime()
        frameTimestamps.append(now)
        totalFrames += 1

        // Keep only timestamps from the last second
        frameTimestamps = frameTimestamps.filter { now - $0 < 1.0 }
        currentFPS = Double(frameTimestamps.count)
    }

    // MARK: - Persistence

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadPersistedSettings()
    }

    // MARK: - UserDefaults Keys

    enum Keys {
        // MARK: Keys - General

        static let avatarModelURL = "parvitar.avatarModelURL"
        static let avatarModelBookmark = "parvitar.avatarModelBookmark"
        static let selectedCameraID = "parvitar.selectedCameraID"
        static let useCameraFillLight = "parvitar.useCameraFillLight"
        static let selectedAudioDeviceID = "parvitar.selectedAudioDeviceID"
        static let showBlendshapeDebug = "parvitar.showBlendshapeDebug"
        static let showHandTrackingOverlay = "parvitar.showHandTrackingOverlay"
        static let useMockTracker = "parvitar.useMockTracker"
        static let useMockRenderer = "parvitar.useMockRenderer"
        static let rendererType = "parvitar.rendererType"
        static let useMirrorMode = "parvitar.useMirrorMode"
        static let isHandTrackingEnabled = "parvitar.isHandTrackingEnabled"
        static let useGlassesMode = "parvitar.useGlassesMode"
        static let useSymmetricBlink = "parvitar.useSymmetricBlink"
        static let useTrackingStabilization = "parvitar.useTrackingStabilization"
        static let useArtificialBlink = "parvitar.useArtificialBlink"
        static let useAudioDrivenMouth = "parvitar.useAudioDrivenMouth"
        static let useAudioMouthFallback = "parvitar.useAudioMouthFallback"
        static let audioMouthSensitivity = "parvitar.audioMouthSensitivity"
        static let useRealCameraPassthrough = "parvitar.useRealCameraPassthrough"
        static let headSensitivity = "parvitar.headSensitivity"
        static let expressionSensitivity = "parvitar.expressionSensitivity"
        static let smoothingAmount = "parvitar.smoothingAmount"
        static let eyeSmoothing = "parvitar.eyeSmoothing"
        static let mouthSmoothing = "parvitar.mouthSmoothing"
        static let handSmoothing = "parvitar.handSmoothing"
        static let proceduralPupilDeadband = "parvitar.proceduralPupilDeadband"
        static let proceduralPupilSmoothing = "parvitar.proceduralPupilSmoothing"
        static let mouthHeightOffset = "parvitar.mouthHeightOffset"
        static let cameraZoom = "parvitar.cameraZoom"
        static let cameraOrbit = "parvitar.cameraOrbit"
        static let cameraHeightOffset = "parvitar.cameraHeightOffset"

        // MARK: Keys - Pixel Renderer

        static let pixelHeadTiltSensitivity = "parvitar.pixelHeadTiltSensitivity"
        static let pixelEyeBlinkSensitivity = "parvitar.pixelEyeBlinkSensitivity"
        static let pixelMouthSensitivity = "parvitar.pixelMouthSensitivity"
        static let pixelEyeGazeSensitivity = "parvitar.pixelEyeGazeSensitivity"
        static let pixelManualOverride = "parvitar.pixelManualOverride"
        static let pixelManualHeadTilt = "parvitar.pixelManualHeadTilt"
        static let pixelManualEyes = "parvitar.pixelManualEyes"
        static let pixelManualMouth = "parvitar.pixelManualMouth"
        static let pixelManualExpression = "parvitar.pixelManualExpression"

        // MARK: Keys - Procedural Renderer

        static let proceduralStyle = "parvitar.proceduralStyle"
        static let proceduralDrawingStyle = "parvitar.proceduralDrawingStyle"
        static let proceduralHandStyle = "parvitar.proceduralHandStyle"
        static let proceduralColor = "parvitar.proceduralColor"
        static let proceduralHandColor = "parvitar.proceduralHandColor"
        static let proceduralHeadFillColor = "parvitar.proceduralHeadFillColor"
        static let proceduralEyeBackgroundColor = "parvitar.proceduralEyeBackgroundColor"
        static let proceduralEyePupilColor = "parvitar.proceduralEyePupilColor"
        static let proceduralEyeStrokeColor = "parvitar.proceduralEyeStrokeColor"
        static let proceduralHairColor = "parvitar.proceduralHairColor"
        static let proceduralMouthColor = "parvitar.proceduralMouthColor"
        static let proceduralMouthFillColor = "parvitar.proceduralMouthFillColor"
        static let proceduralNecktieColor = "parvitar.proceduralNecktieColor"
        static let proceduralAntennaColor = "parvitar.proceduralAntennaColor"
        static let proceduralGlassesColor = "parvitar.proceduralGlassesColor"
        static let proceduralGlassesFillColor = "parvitar.proceduralGlassesFillColor"
        static let proceduralEarringsColor = "parvitar.proceduralEarringsColor"
        static let proceduralNecklaceColor = "parvitar.proceduralNecklaceColor"
        static let proceduralBeanieColor = "parvitar.proceduralBeanieColor"
        static let proceduralDHHeadphoneColor = "parvitar.proceduralDHHeadphoneColor"
        static let proceduralEyeSize = "parvitar.proceduralEyeSize"
        static let proceduralPupilSize = "parvitar.proceduralPupilSize"
        static let proceduralHandSize = "parvitar.proceduralHandSize"
        static let proceduralArmThickness = "parvitar.proceduralArmThickness"
        static let proceduralHeadlineThickness = "parvitar.proceduralHeadlineThickness"
        static let proceduralEyeStrokeThickness = "parvitar.proceduralEyeStrokeThickness"
        static let proceduralUseBinaryEyes = "parvitar.proceduralUseBinaryEyes"
        static let proceduralMouthSize = "parvitar.proceduralMouthSize"
        static let proceduralMouthWidth = "parvitar.proceduralMouthWidth"
        static let proceduralMouthHeight = "parvitar.proceduralMouthHeight"
        static let proceduralHairStyle = "parvitar.proceduralHairStyle"
        static let proceduralFillSpikeHair = "parvitar.proceduralFillSpikeHair"
        static let proceduralShowNecktie = "parvitar.proceduralShowNecktie"
        static let proceduralShowAntennae = "parvitar.proceduralShowAntennae"
        static let proceduralShowGlasses = "parvitar.proceduralShowGlasses"
        static let proceduralShowEarrings = "parvitar.proceduralShowEarrings"
        static let proceduralShowNecklace = "parvitar.proceduralShowNecklace"
        static let proceduralShowBeanie = "parvitar.proceduralShowBeanie"
        static let proceduralShowDHHeadphones = "parvitar.proceduralShowDHHeadphones"
        static let proceduralShowDHHeadphoneMic = "parvitar.proceduralShowDHHeadphoneMic"
        static let proceduralAvatarPresets = "parvitar.proceduralAvatarPresets"

        // MARK: Keys - Procedural Calibration

        static let proceduralHandCalibrationScaleX = "parvitar.proceduralHandCalibrationScaleX"
        static let proceduralHandCalibrationScaleY = "parvitar.proceduralHandCalibrationScaleY"
        static let proceduralHandCalibrationOffsetX = "parvitar.proceduralHandCalibrationOffsetX"
        static let proceduralHandCalibrationOffsetY = "parvitar.proceduralHandCalibrationOffsetY"
        static let proceduralHandCalibrationTopCaptured = "parvitar.proceduralHandCalibrationTopCaptured"
        static let proceduralHandCalibrationLeftCaptured = "parvitar.proceduralHandCalibrationLeftCaptured"
        static let proceduralHandCalibrationRightCaptured = "parvitar.proceduralHandCalibrationRightCaptured"
        static let proceduralHandCalibrationBottomCaptured = "parvitar.proceduralHandCalibrationBottomCaptured"
        static let proceduralHandCalibrationConfidence = "parvitar.proceduralHandCalibrationConfidence"

        // MARK: Keys - Background and Startup

        static let backgroundMode = "parvitar.backgroundMode"
        static let useGreenScreen = "parvitar.useGreenScreen"
        static let autoStartPipeline = "parvitar.autoStartPipeline"
    }
}
