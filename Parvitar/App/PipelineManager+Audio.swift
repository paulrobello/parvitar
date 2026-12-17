// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

@MainActor
extension PipelineManager {
    func requestMicrophoneAndStartAudio(logDenied: Bool = false) {
        Task {
            let granted = await MicrophonePermissions.requestAccess()
            microphoneAuthorized = granted
            if granted {
                try? self.audioManager.start()
            } else if logDenied {
                self.logger.warning("Microphone access not granted — audio mouth disabled")
            }
        }
    }

    /// Updates audio device ID.
    func setAudioDeviceID(_ deviceID: String?) {
        audioManager.selectedDeviceID = deviceID
        if isRunning, audioManager.currentVolume > 0 || tracker != nil {
            // Restart audio to apply new device
            audioManager.stop()
            requestMicrophoneAndStartAudio()
        }
    }

    /// Updates audio-driven mouth.
    func setAudioDrivenMouth(_ enabled: Bool, appState: AppState) {
        if isRunning, enabled || appState.useAudioMouthFallback {
            requestMicrophoneAndStartAudio()
        } else if isRunning, !enabled, !appState.useAudioMouthFallback {
            audioManager.stop()
        }
    }

    /// Updates audio mouth fallback.
    func setAudioMouthFallback(_ enabled: Bool, appState: AppState) {
        if isRunning, enabled || appState.useAudioDrivenMouth {
            requestMicrophoneAndStartAudio()
        } else if isRunning, !enabled, !appState.useAudioDrivenMouth {
            audioManager.stop()
        }
    }

    /// Updates audio mouth sensitivity.
    func setAudioMouthSensitivity(_ value: Double) {
        audioManager.sensitivity = Float(value)
    }

    /// Applies audio-driven mouth movement if enabled or as a fallback.
    func applyAudioMouth(to data: inout BlendshapeData, appState: AppState) {
        let shouldApply = appState.useAudioDrivenMouth || (appState.useAudioMouthFallback && !data.isFaceDetected)

        if shouldApply {
            let vol = audioManager.currentVolume
            data[.jawOpen] = vol
            // Close mouth if jaw is open
            data[.mouthClose] = 0

            // Set responsive smoothing for audio mouth
            if let vision = tracker as? VisionTracker {
                vision.mouthSmoothing = 0.1
            }
        } else {
            // Restore user smoothing for face tracking
            if let vision = tracker as? VisionTracker {
                vision.mouthSmoothing = Float(appState.mouthSmoothing)
            }
        }
    }
}
