// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AVFoundation
import Foundation
import os

/// Manages microphone input and provides real-time audio analysis (volume/RMS).
/// Uses AVCaptureSession to robustly trigger macOS microphone permission prompts.
@MainActor
@Observable
final class AudioManager: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "AudioManager"
    )

    private var captureSession: AVCaptureSession?
    private var audioOutput: AVCaptureAudioDataOutput?

    /// Information about an available audio input device.
    struct AudioDevice: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
    }

    /// List of available audio input devices.
    private(set) var availableDevices: [AudioDevice] = []

    /// Currently selected device ID. nil means system default.
    var selectedDeviceID: String?

    /// Current normalized volume level [0.0, 1.0].
    var currentVolume: Float = 0.0

    /// Smoothing factor for volume changes (0.0 - 1.0).
    var volumeSmoothing: Float = 0.3

    /// Sensitivity multiplier for volume.
    var sensitivity: Float = 2.0

    private var isRunning = false

    /// Refreshes the list of available audio input devices.
    func refreshDevices() {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInMicrophone, .externalUnknown],
            mediaType: .audio,
            position: .unspecified
        )
        let devices = discoverySession.devices
        availableDevices = devices.map { AudioDevice(id: $0.uniqueID, name: $0.localizedName) }
        logger.info("Refreshed audio devices: \(self.availableDevices.count) found")
    }

    /// Starts capturing audio.
    func start() throws {
        guard !isRunning else { return }

        let session = AVCaptureSession()
        session.beginConfiguration()

        // Find input device
        let device: AVCaptureDevice? = if let selectedID = selectedDeviceID {
            AVCaptureDevice(uniqueID: selectedID)
        } else {
            AVCaptureDevice.default(for: .audio)
        }

        guard let inputDevice = device else {
            logger.error("No audio input device found")
            return
        }

        let input = try AVCaptureDeviceInput(device: inputDevice)
        if session.canAddInput(input) {
            session.addInput(input)
        }

        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let queue = DispatchQueue(label: "dev.probello.parvitar.audio-analysis", qos: .userInteractive)
        output.setSampleBufferDelegate(self, queue: queue)

        if session.canAddOutput(output) {
            session.addOutput(output)
        }

        session.commitConfiguration()
        session.startRunning()

        self.captureSession = session
        self.audioOutput = output
        self.isRunning = true
        logger.info("Audio capture session started with device: \(inputDevice.localizedName)")
    }

    /// Stops audio capture.
    func stop() {
        guard isRunning else { return }

        captureSession?.stopRunning()
        captureSession = nil
        audioOutput = nil
        isRunning = false
        currentVolume = 0.0
        logger.info("Audio engine stopped")
    }

    // MARK: - AVCaptureAudioDataOutputSampleBufferDelegate

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from _: AVCaptureConnection) {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }

        let length = CMBlockBufferGetDataLength(blockBuffer)
        guard length > 0, length.isMultiple(of: MemoryLayout<Float>.stride) else { return }
        var data = [Float](repeating: 0, count: length / MemoryLayout<Float>.stride)
        let status = data.withUnsafeMutableBytes { bytes in
            CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: length, destination: bytes.baseAddress!)
        }
        guard status == noErr else { return }
        let rms = sqrt(data.reduce(0) { $0 + $1 * $1 } / Float(data.count))
        guard rms.isFinite else { return }
        let source = ObjectIdentifier(output)

        Task { @MainActor in
            guard let audioOutput, ObjectIdentifier(audioOutput) == source else { return }
            let normalized = min(1.0, rms * 10.0 * self.sensitivity)
            self.currentVolume += volumeSmoothing * (normalized - self.currentVolume)
        }
    }
}
