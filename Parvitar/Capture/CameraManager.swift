// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AVFoundation
import CoreVideo
import Foundation
import os

/// Manages webcam capture using AVFoundation.
///
/// Provides 720p BGRA frames at 30fps, with camera device selection
/// and automatic exclusion of the Parvitar virtual camera.
@MainActor
final class CameraManager: NSObject, ObservableObject {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "CameraManager"
    )

    private let captureSession = AVCaptureSession()
    private var videoOutput: AVCaptureVideoDataOutput?
    private var captureRequested = false
    private let videoQueue = DispatchQueue(label: "dev.probello.parvitar.camera", qos: .userInteractive)

    /// Available physical cameras (excluding Parvitar).
    @Published var availableCameras: [AVCaptureDevice] = []

    /// Currently selected camera.
    @Published var selectedCamera: AVCaptureDevice?

    /// Whether capture is currently active.
    @Published var isCapturing = false

    /// Whether the session was interrupted (e.g. camera unplugged).
    @Published var isInterrupted = false

    /// Whether fill light (torch) is currently enabled.
    @Published private(set) var isFillLightEnabled = false

    /// Human-readable error when a camera problem occurs.
    @Published var lastError: String?

    /// Callback for each captured video frame.
    nonisolated(unsafe) var onFrame: ((CVPixelBuffer, TimeInterval) -> Void)?

    /// Called on the main actor when capture state changes unexpectedly (disconnect/reconnect).
    var onStateChange: (() -> Void)?

    /// Whether the selected camera supports torch/fill light.
    var isFillLightSupported: Bool {
        guard let camera = selectedCamera else { return false }
        return camera.hasTorch && camera.isTorchModeSupported(.on)
    }

    override init() {
        super.init()
        refreshCameraList()
        observeSessionNotifications()
        observeDeviceNotifications()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Refreshes the list of available cameras, excluding Parvitar's virtual camera.
    func refreshCameraList() {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        )

        availableCameras = discoverySession.devices.filter { device in
            !device.localizedName.contains(ParvitarConstants.cameraDeviceName)
        }

        if selectedCamera == nil {
            selectedCamera = availableCameras.first
        }

        logger.info("Found \(self.availableCameras.count) cameras")
    }

    /// Starts capturing from the selected camera.
    func startCapture() throws {
        captureRequested = true
        guard let camera = selectedCamera else {
            throw CameraError.noCameraSelected
        }

        captureSession.beginConfiguration()

        // Remove existing inputs
        for input in captureSession.inputs {
            captureSession.removeInput(input)
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            captureSession.commitConfiguration()
            throw error
        }
        guard captureSession.canAddInput(input) else {
            captureSession.commitConfiguration()
            throw CameraError.cannotAddInput
        }
        captureSession.addInput(input)

        // Configure video output
        if videoOutput == nil {
            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: ParvitarConstants.pixelFormat
            ]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoQueue)

            guard captureSession.canAddOutput(output) else {
                captureSession.commitConfiguration()
                throw CameraError.cannotAddOutput
            }
            captureSession.addOutput(output)
            videoOutput = output
        }

        // Set session preset
        if captureSession.canSetSessionPreset(.hd1280x720) {
            captureSession.sessionPreset = .hd1280x720
        }

        captureSession.commitConfiguration()
        captureSession.startRunning()
        applyFillLightPreference()
        isCapturing = true
        logger.info("Started capture from: \(camera.localizedName)")
    }

    /// Stops camera capture.
    func stopCapture() {
        captureRequested = false
        isInterrupted = false
        if let camera = selectedCamera,
           camera.hasTorch,
           camera.isTorchActive,
           camera.isTorchModeSupported(.off) {
            do {
                try camera.lockForConfiguration()
                camera.torchMode = .off
                camera.unlockForConfiguration()
            } catch {
                logger.debug("Failed to disable torch on stop: \(error.localizedDescription)")
            }
        }
        captureSession.stopRunning()
        isCapturing = false
        logger.info("Stopped capture")
    }

    /// Selects a camera by its unique ID.
    func selectCamera(uniqueID: String) {
        guard let camera = availableCameras.first(where: { $0.uniqueID == uniqueID }) else {
            logger.warning("Camera not found: \(uniqueID)")
            return
        }
        let restart = captureRequested
        if isCapturing { stopCapture() }
        selectedCamera = camera
        if restart {
            try? startCapture()
        } else {
            applyFillLightPreference()
        }
    }

    /// Enables or disables fill light when supported by the selected camera.
    func setFillLightEnabled(_ enabled: Bool) {
        isFillLightEnabled = enabled
        applyFillLightPreference()
    }

    private func applyFillLightPreference() {
        guard let camera = selectedCamera, isFillLightSupported else {
            isFillLightEnabled = false
            return
        }

        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }

            if isFillLightEnabled {
                try camera.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else if camera.isTorchModeSupported(.off) {
                camera.torchMode = .off
            }
        } catch {
            logger.error("Failed to update fill light: \(error.localizedDescription)")
            isFillLightEnabled = false
        }
    }

    // MARK: - Session & Device Notifications

    private func observeSessionNotifications() {
        let nc = NotificationCenter.default

        nc.addObserver(
            forName: .AVCaptureSessionWasInterrupted,
            object: captureSession,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isInterrupted = true
                self.lastError = "Camera interrupted"
                self.logger.warning("Session interrupted")
                self.onStateChange?()
            }
        }

        nc.addObserver(
            forName: .AVCaptureSessionInterruptionEnded,
            object: captureSession,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isInterrupted = false
                self.lastError = nil
                self.logger.info("Session interruption ended — resuming")
                self.onStateChange?()
            }
        }

        nc.addObserver(
            forName: .AVCaptureSessionRuntimeError,
            object: captureSession,
            queue: .main
        ) { [weak self] notification in
            let desc = (notification.userInfo?[AVCaptureSessionErrorKey] as? AVError)?
                .localizedDescription ?? "Unknown runtime error"
            Task { @MainActor in
                guard let self else { return }
                self.lastError = desc
                self.isCapturing = false
                self.logger.error("Session runtime error: \(desc)")
                // Attempt to restart after a brief delay
                try? await Task.sleep(for: .seconds(1))
                self.attemptRecovery()
            }
        }
    }

    private func observeDeviceNotifications() {
        let nc = NotificationCenter.default

        nc.addObserver(
            forName: NSNotification.Name.AVCaptureDeviceWasConnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.logger.info("Camera device connected")
                self.refreshCameraList()
                // If we were interrupted, try to recover
                if self.isInterrupted || (!self.isCapturing && self.selectedCamera != nil) {
                    self.attemptRecovery()
                }
            }
        }

        nc.addObserver(
            forName: NSNotification.Name.AVCaptureDeviceWasDisconnected,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let device = notification.object as? AVCaptureDevice
            let deviceName = device?.localizedName ?? "Unknown"
            let deviceID = device?.uniqueID
            Task { @MainActor in
                guard let self else { return }
                self.logger.warning("Camera device disconnected: \(deviceName)")
                self.refreshCameraList()

                // If the disconnected device was our selected camera, update state
                if deviceID != nil, deviceID == self.selectedCamera?.uniqueID {
                    self.isCapturing = false
                    self.lastError = "\(deviceName) disconnected"
                    // Try to fall back to another camera
                    if let fallback = self.availableCameras.first {
                        self.selectedCamera = fallback
                        self.logger.info("Falling back to camera: \(fallback.localizedName)")
                        self.attemptRecovery()
                    } else {
                        self.selectedCamera = nil
                        self.onStateChange?()
                    }
                }
            }
        }
    }

    /// Attempts to restart capture after a disruption.
    private func attemptRecovery() {
        guard captureRequested else { return }
        guard selectedCamera != nil else {
            logger.info("No camera available for recovery")
            return
        }
        do {
            try startCapture()
            lastError = nil
            isInterrupted = false
            logger.info("Camera recovery succeeded")
        } catch {
            lastError = "Recovery failed: \(error.localizedDescription)"
            logger.error("Camera recovery failed: \(error.localizedDescription)")
        }
        onStateChange?()
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from _: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        onFrame?(pixelBuffer, timestamp)
    }

    nonisolated func captureOutput(
        _: AVCaptureOutput,
        didDrop _: CMSampleBuffer,
        from _: AVCaptureConnection
    ) {
        // Frame dropped — this is expected under load
    }
}

// MARK: - Camera Errors

enum CameraError: Error, LocalizedError {
    case noCameraSelected
    case cannotAddInput
    case cannotAddOutput
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .noCameraSelected:
            "No camera selected"
        case .cannotAddInput:
            "Cannot add camera input to capture session"
        case .cannotAddOutput:
            "Cannot add video output to capture session"
        case .permissionDenied:
            "Camera access permission denied"
        }
    }
}
