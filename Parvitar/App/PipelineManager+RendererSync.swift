// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import VRMRealityKit

@MainActor
extension PipelineManager {
    func withVisionTracker(_ update: (VisionTracker) -> Void) {
        guard let vision = tracker as? VisionTracker else { return }
        update(vision)
    }

    func withVRMRenderer(_ update: (VRMAvatarRenderer) -> Void) {
        guard let vrmRenderer = renderer as? VRMAvatarRenderer else { return }
        update(vrmRenderer)
    }

    func withPixelRenderer(_ update: (PixelAvatarRenderer) -> Void) {
        guard let pixelRenderer = renderer as? PixelAvatarRenderer else { return }
        update(pixelRenderer)
    }

    func withProceduralRenderer(_ update: (ProceduralAvatarRenderer) -> Void) {
        guard let proceduralRenderer = renderer as? ProceduralAvatarRenderer else { return }
        update(proceduralRenderer)
    }

    func updatePixelRenderer<Value>(
        _ keyPath: ReferenceWritableKeyPath<PixelAvatarRenderer, Value>,
        with value: Value
    ) {
        withPixelRenderer { renderer in
            renderer[keyPath: keyPath] = value
        }
    }

    func updateProceduralRenderer<Value>(
        _ keyPath: ReferenceWritableKeyPath<ProceduralAvatarRenderer, Value>,
        with value: Value
    ) {
        withProceduralRenderer { renderer in
            renderer[keyPath: keyPath] = value
        }
    }

    /// Updates glasses mode on the active Vision tracker.
    func setGlassesMode(_ enabled: Bool) {
        withVisionTracker { vision in
            vision.tuning.glassesMode = enabled
        }
    }

    /// Updates hand tracking on the active tracker.
    func setHandTrackingEnabled(_ enabled: Bool) {
        tracker?.isHandTrackingEnabled = enabled
        if !enabled, let activeState {
            activeState.latestBlendshapes.leftHand = HandData()
            activeState.latestBlendshapes.rightHand = HandData()
            activeState.latestBlendshapes.gestures.removeAll()
        }
    }

    /// Selects the active camera source and recalibrates tracking for the new optical profile.
    func setCameraSource(_ uniqueID: String, appState: AppState) {
        resetTrackingStabilizationState()
        cameraManager.selectCamera(uniqueID: uniqueID)
        isCameraCapturing = cameraManager.isCapturing
        appState.selectedCameraID = uniqueID
        setCameraFillLight(appState.useCameraFillLight, appState: appState)
        withVisionTracker { vision in
            vision.recalibrate()
        }
    }

    /// Updates camera fill light when supported by the active camera.
    func setCameraFillLight(_ enabled: Bool, appState: AppState) {
        cameraManager.setFillLightEnabled(enabled)
        if enabled, !cameraManager.isFillLightSupported {
            appState.useCameraFillLight = false
        }
    }

    func setHeadSensitivity(_ value: Double) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.headSensitivity = Float(value)
        }
    }

    /// Updates expression sensitivity on the active tracker.
    func setExpressionSensitivity(_ value: Double) {
        withVisionTracker { vision in
            vision.tuning.expressionSensitivity = Float(value)
        }
    }

    /// Updates pixel renderer head tilt sensitivity.
    func setPixelHeadTiltSensitivity(_ value: Double) {
        updatePixelRenderer(\.headTiltSensitivity, with: Float(value))
    }

    /// Updates pixel renderer eye blink sensitivity.
    func setPixelEyeBlinkSensitivity(_ value: Double) {
        updatePixelRenderer(\.eyeBlinkSensitivity, with: Float(value))
    }

    /// Updates pixel renderer mouth sensitivity.
    func setPixelMouthSensitivity(_ value: Double) {
        updatePixelRenderer(\.mouthSensitivity, with: Float(value))
    }

    /// Updates pixel renderer eye gaze sensitivity.
    func setPixelEyeGazeSensitivity(_ value: Double) {
        updatePixelRenderer(\.eyeGazeSensitivity, with: Float(value))
    }

    /// Updates pixel renderer manual override mode.
    func setPixelManualOverride(_ enabled: Bool) {
        updatePixelRenderer(\.manualOverride, with: enabled)
    }

    /// Updates pixel renderer manual head tilt.
    func setPixelManualHeadTilt(_ headTilt: PixelManualHeadTilt) {
        updatePixelRenderer(\.manualHeadTilt, with: headTilt)
    }

    /// Updates pixel renderer manual eye state.
    func setPixelManualEyes(_ eyes: PixelManualEyes) {
        updatePixelRenderer(\.manualEyes, with: eyes)
    }

    /// Updates pixel renderer manual mouth state.
    func setPixelManualMouth(_ mouth: PixelManualMouth) {
        updatePixelRenderer(\.manualMouth, with: mouth)
    }

    /// Updates pixel renderer manual expression state.
    func setPixelManualExpression(_ expression: PixelManualExpression) {
        updatePixelRenderer(\.manualExpression, with: expression)
    }

    /// Updates smoothing amount on the active Vision tracker.
    func setSmoothingAmount(_ value: Double) {
        withVisionTracker { vision in
            vision.tuning.smoothingAmount = Float(value)
        }
    }

    /// Updates eye smoothing on the active Vision tracker.
    func setEyeSmoothing(_ value: Double) {
        withVisionTracker { vision in
            vision.tuning.eyeSmoothing = Float(value)
        }
    }

    /// Updates mouth smoothing on the active Vision tracker.
    func setMouthSmoothing(_ value: Double) {
        withVisionTracker { vision in
            vision.tuning.mouthSmoothing = Float(value)
        }
    }

    /// Updates hand smoothing on the active Vision tracker.
    func setHandSmoothing(_ value: Double) {
        withVisionTracker { vision in
            vision.tuning.handSmoothing = Float(value)
        }
    }

    /// Updates symmetric blink.
    func setSymmetricBlink(_ enabled: Bool) {
        withVisionTracker { vision in
            vision.tuning.useSymmetricBlink = enabled
        }
    }

    /// Updates artificial blink.
    func setArtificialBlink(_: Bool) {
        resetArtificialBlink()
    }

    /// Updates tracking stabilization mode.
    func setTrackingStabilizationEnabled(_ enabled: Bool) {
        if !enabled {
            resetTrackingStabilizationState()
        }
    }

    func setMouthHeightOffset(_ value: Double) {
        updatePixelRenderer(\.mouthHeightOffset, with: Float(value))
    }

    /// Updates whether local preview should use direct physical camera passthrough.
    /// Virtual camera output remains avatar-only.
    func setRealCameraPassthrough(_ enabled: Bool, appState: AppState) {
        guard isRunning else { return }
        if enabled {
            if !cameraManager.isCapturing {
                try? cameraManager.startCapture()
            }
        } else if appState.useMockTracker, cameraManager.isCapturing {
            cameraManager.stopCapture()
        }
        isCameraCapturing = cameraManager.isCapturing
    }

    /// Updates mirror mode on the active renderer.
    func setMirrorMode(_ enabled: Bool) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.mirrorMode = enabled
        }
        withPixelRenderer { pixelRenderer in
            pixelRenderer.mirrorMode = enabled
        }
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.mirrorMode = enabled
        }
    }

    /// Updates background mode on the active renderer.
    func setBackgroundMode(_ mode: BackgroundMode) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.backgroundMode = mode
            vrmRenderer.updateBackground()
        }
        withPixelRenderer { pixelRenderer in
            pixelRenderer.backgroundMode = mode
            pixelRenderer.updateBackground()
        }
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.backgroundMode = mode
            proceduralRenderer.updateBackground()
        }
    }

    /// Updates background color on the active renderer.
    func setBackgroundColor(_ color: NSColor) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.backgroundColor = color
            vrmRenderer.updateBackground()
        }
        withPixelRenderer { pixelRenderer in
            pixelRenderer.backgroundColor = color
            pixelRenderer.updateBackground()
        }
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.backgroundColor = color
            proceduralRenderer.updateBackground()
        }
    }

    /// Updates background image URL on the active renderer.
    func setBackgroundImageURL(_ url: URL?) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.backgroundImageURL = url
            vrmRenderer.updateBackground()
        }
        withPixelRenderer { pixelRenderer in
            pixelRenderer.backgroundImageURL = url
            pixelRenderer.updateBackground()
        }
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.backgroundImageURL = url
            proceduralRenderer.updateBackground()
        }
    }

    /// Updates camera zoom on the active renderer.
    func setCameraZoom(_ value: Float) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.cameraZoom = value
            vrmRenderer.updateCamera()
        }
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.cameraZoom = CGFloat(value)
        }
        withPixelRenderer { pixelRenderer in
            pixelRenderer.cameraZoom = value
        }
    }

    /// Updates camera orbit angle on the active VRM renderer.
    func setCameraOrbit(_ value: Float) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.cameraOrbit = value
            vrmRenderer.updateCamera()
        }
    }

    /// Updates camera height offset on the active renderer.
    func setCameraHeightOffset(_ value: Float) {
        withVRMRenderer { vrmRenderer in
            vrmRenderer.cameraHeightOffset = value
            vrmRenderer.updateCamera()
        }
        withProceduralRenderer { proceduralRenderer in
            proceduralRenderer.cameraHeightOffset = CGFloat(value)
        }
        withPixelRenderer { pixelRenderer in
            pixelRenderer.cameraHeightOffset = value
        }
    }

    func resetCamera() {
        withVRMRenderer { $0.resetCamera() }
        updatePixelRenderer(\.cameraZoom, with: 1.2)
        updatePixelRenderer(\.cameraHeightOffset, with: 0)
        updateProceduralRenderer(\.cameraZoom, with: 1.2)
        updateProceduralRenderer(\.cameraHeightOffset, with: 0)
    }

    /// Triggers an emote on the active VRM renderer.
    func triggerEmote(_ preset: ExpressionPreset) {
        if let vrmRenderer = renderer as? VRMAvatarRenderer {
            vrmRenderer.triggerEmote(preset)
        }
    }
}
