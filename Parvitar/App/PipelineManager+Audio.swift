// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

@MainActor
extension PipelineManager {
    func requestMicrophoneAndStartAudio(logDenied: Bool = false) {
        guard let session = sessionID else { return }
        Task {
            let granted = await MicrophonePermissions.requestAccess()
            microphoneAuthorized = granted
            guard sessionID == session, let activeState,
                  activeState.useAudioDrivenMouth || activeState.useAudioMouthFallback else { return }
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
        if isRunning, let activeState, activeState.useAudioDrivenMouth || activeState.useAudioMouthFallback {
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
            data[.jawOpen] = audioManager.currentVolume
            data[.mouthClose] = 0
        }
    }
}
