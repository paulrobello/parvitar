// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreImage
import CoreVideo
import Foundation
import os
import simd

/// Orchestrates the full pipeline: camera → tracking → rendering → preview/sink.
@MainActor
@Observable
final class PipelineManager {
    let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "PipelineManager"
    )

    // MARK: - Published State

    /// The latest rendered frame as an NSImage for SwiftUI preview.
    var previewImage: NSImage?

    /// Whether the pipeline is actively running.
    var isRunning = false

    /// Whether the camera is currently capturing (mirrors CameraManager for SwiftUI observation).
    var isCameraCapturing = false

    @ObservationIgnored var sessionID: UUID?
    @ObservationIgnored var loadGeneration: UInt64 = 0
    var modelLoadError: String?

    /// Whether the avatar is currently loading.
    var isModelLoading = false

    /// Mirrors the system microphone permission so views that show it re-render when it changes.
    @MainActor var microphoneAuthorized = MicrophonePermissions.status == .authorized

    // MARK: - Components

    let cameraManager = CameraManager()
    let extensionInstaller = ExtensionInstaller()
    let extensionBridge = ExtensionBridge()
    let sinkStreamManager = SinkStreamManager()
    let audioManager = AudioManager()

    var renderer: (any AvatarRenderer)?

    @ObservationIgnored weak var activeState: AppState?
    @ObservationIgnored var activeRendererType: RendererType?
    var tracker: (any FaceTrackingEngine)?
    var latestCameraFrame: CVPixelBuffer?
    var fallbackPool: CVPixelBufferPool?
    var fallbackFrameNumber: UInt64 = 0
    var renderLogCounter: UInt64 = 0

    /// Returns the Vision tracker if active, for recalibration access.
    var visionTracker: VisionTracker? {
        tracker as? VisionTracker
    }

    var renderTimer: Timer?
    let ciContext = CIContext()

    // MARK: - Artificial Blink State

    private var nextBlinkTime: TimeInterval = 0
    private var blinkPhase: BlinkPhase = .open
    private var blinkPhaseStart: TimeInterval = 0
    private var blinksRemaining: Int = 0

    private enum BlinkPhase {
        case open, closing, closed, opening
        static let closeDuration: Float = 0.07
        static let holdDuration: Float = 0.03
        static let openDuration: Float = 0.10
        static let doublePause: Float = 0.08
    }

    // MARK: - Tracking Stabilization

    private var lastStableTrackingData: BlendshapeData?
    private var recoveryCandidate: BlendshapeData?
    private var isTrackingFrozen = false
    private var stableTrackingFrames = 0
    private let stabilizationRecoveryFrames = 4

    private let stabilizationHeadRotationJumpThreshold: Float = 0.55
    private let stabilizationHeadTranslationJumpThreshold: Float = 0.08
    private let stabilizationFaceCenterJumpThreshold: Float = 0.12
    private let stabilizationFaceSizeJumpThreshold: Float = 0.14
    private let stabilizationHardHeadRotationJumpThreshold: Float = 0.95
    private let stabilizationHardFaceCenterJumpThreshold: Float = 0.26

    // MARK: - Artificial Blink

    /// Computes the artificial blink value (0 = open, ~0.75 = closed) for the current frame.
    private func computeArtificialBlink() -> Float {
        let now = CACurrentMediaTime()

        if nextBlinkTime == 0 {
            nextBlinkTime = now + Double.random(in: 3.0 ... 6.0)
        }

        let maxBlink: Float = 0.75

        switch blinkPhase {
        case .open:
            if now >= nextBlinkTime {
                blinksRemaining = Double.random(in: 0 ... 1) < 0.2 ? 2 : 1
                blinkPhase = .closing
                blinkPhaseStart = now
            }
            return 0

        case .closing:
            let elapsed = max(0, Float(now - blinkPhaseStart))
            let progress = elapsed / BlinkPhase.closeDuration
            if progress >= 1.0 {
                blinkPhase = .closed
                blinkPhaseStart = now
                return maxBlink
            }
            return progress * progress * maxBlink

        case .closed:
            let elapsed = Float(now - blinkPhaseStart)
            if elapsed >= BlinkPhase.holdDuration {
                blinkPhase = .opening
                blinkPhaseStart = now
            }
            return maxBlink

        case .opening:
            let elapsed = Float(now - blinkPhaseStart)
            let progress = elapsed / BlinkPhase.openDuration
            if progress >= 1.0 {
                blinksRemaining -= 1
                if blinksRemaining > 0 {
                    blinkPhase = .closing
                    blinkPhaseStart = now + Double(BlinkPhase.doublePause)
                } else {
                    blinkPhase = .open
                    nextBlinkTime = now + Double.random(in: 3.0 ... 10.0)
                }
                return 0
            }
            let t = 1.0 - progress
            return t * t * maxBlink
        }
    }

    func resetArtificialBlink() {
        blinkPhase = .open
        nextBlinkTime = 0
    }

    /// Applies global symmetric and artificial blinks to the given blendshape data.
    func applyGlobalBlinks(to data: inout BlendshapeData, appState: AppState) {
        // Apply Global Symmetric Blink
        if appState.useSymmetricBlink {
            let avg = (data[.eyeBlinkLeft] + data[.eyeBlinkRight]) / 2.0
            data[.eyeBlinkLeft] = avg
            data[.eyeBlinkRight] = avg
        }

        // Apply Global Artificial Blink
        if appState.useArtificialBlink {
            let blinkValue = self.computeArtificialBlink()
            data[.eyeBlinkLeft] = blinkValue
            data[.eyeBlinkRight] = blinkValue
        }
    }

    /// Holds the last stable frame when tracking becomes erratic.
    func applyTrackingStabilization(to data: BlendshapeData, appState: AppState) -> BlendshapeData {
        guard appState.useTrackingStabilization else {
            resetTrackingStabilizationState()
            return data
        }
        guard let stable = lastStableTrackingData else {
            if data.isFaceDetected { lastStableTrackingData = data }
            return data
        }

        if !data.isFaceDetected || isTrackingFrozen || isTrackingUnstable(data, comparedTo: stable) {
            isTrackingFrozen = true
            if data.isFaceDetected {
                // Compare a new pose with its own recent samples. It may never return to the old position.
                if let candidate = recoveryCandidate, !isTrackingUnstable(data, comparedTo: candidate) {
                    stableTrackingFrames += 1
                } else {
                    stableTrackingFrames = 1
                }
                recoveryCandidate = data
            } else {
                recoveryCandidate = nil
                stableTrackingFrames = 0
            }
            if stableTrackingFrames < stabilizationRecoveryFrames {
                var held = stable
                held.timestamp = data.timestamp
                held.isFaceDetected = data.isFaceDetected
                held.leftHand = data.leftHand
                held.rightHand = data.rightHand
                held.gestures = data.gestures
                return held
            }
            resetTrackingStabilizationState()
        }
        lastStableTrackingData = data
        return data
    }

    private func isTrackingUnstable(_ current: BlendshapeData, comparedTo lastStable: BlendshapeData) -> Bool {
        let headRotationDelta = simd_length(current.headRotation - lastStable.headRotation)
        let headTranslationDelta = simd_length(current.headTranslation - lastStable.headTranslation)

        let currentFaceCenter = SIMD2<Float>(
            current.faceBounds.x + (current.faceBounds.z * 0.5),
            current.faceBounds.y + (current.faceBounds.w * 0.5)
        )
        let lastFaceCenter = SIMD2<Float>(
            lastStable.faceBounds.x + (lastStable.faceBounds.z * 0.5),
            lastStable.faceBounds.y + (lastStable.faceBounds.w * 0.5)
        )
        let faceCenterDelta = simd_length(currentFaceCenter - lastFaceCenter)

        let widthDelta = abs(current.faceBounds.z - lastStable.faceBounds.z)
        let heightDelta = abs(current.faceBounds.w - lastStable.faceBounds.w)
        let faceSizeJump = widthDelta > stabilizationFaceSizeJumpThreshold ||
            heightDelta > stabilizationFaceSizeJumpThreshold

        if headRotationDelta > stabilizationHardHeadRotationJumpThreshold ||
            faceCenterDelta > stabilizationHardFaceCenterJumpThreshold {
            return true
        }

        let unstableSignalCount = [
            headRotationDelta > stabilizationHeadRotationJumpThreshold,
            headTranslationDelta > stabilizationHeadTranslationJumpThreshold,
            faceCenterDelta > stabilizationFaceCenterJumpThreshold,
            faceSizeJump
        ].count(where: { $0 })

        return unstableSignalCount >= 2
    }

    func resetTrackingStabilizationState() {
        lastStableTrackingData = nil
        recoveryCandidate = nil
        isTrackingFrozen = false
        stableTrackingFrames = 0
    }
}
