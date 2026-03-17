// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreImage
import CoreVideo
import Foundation

@MainActor
extension PipelineManager {
    /// Ensures the system extension is activated so the virtual camera is available.
    func ensureExtensionAvailable() async {
        extensionInstaller.refreshStatusNow()
        // Give the async status request a brief moment to complete.
        try? await Task.sleep(nanoseconds: 500_000_000)

        switch extensionInstaller.installState {
        case .installing, .uninstalling:
            return
        case .installed, .awaitingApproval, .uninstalled, .unknown, .failed:
            do {
                // Re-submit activation to ensure upgrades (newer embedded version)
                // are applied even when an older version is already installed.
                try await extensionInstaller.install()
            } catch {
                logger.error("Automatic extension install failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Starts the full pipeline with the given configuration.
    func start(appState: AppState) {
        guard !isRunning else {
            logger.debug("Pipeline already running, ignoring start")
            return
        }
        logger.info("Starting pipeline — mockTracker=\(appState.useMockTracker), mockRenderer=\(appState.useMockRenderer)")
        resetTrackingStabilizationState()

        // Set up tracker (apply tuning values)
        if appState.useMockTracker {
            let mock = MockTracker()
            mock.onTrackingUpdate = { [weak self, weak appState] data in
                Task { @MainActor in
                    guard let self, let appState else { return }
                    var processedData = self.applyTrackingStabilization(to: data, appState: appState)
                    self.applyGlobalBlinks(to: &processedData, appState: appState)

                    appState.latestBlendshapes = processedData
                    appState.isFaceDetected = processedData.isFaceDetected
                    self.renderer?.updateBlendshapes(processedData)
                }
            }
            try? mock.start()
            tracker = mock
        } else {
            let vision = VisionTracker()
            vision.glassesMode = appState.useGlassesMode
            vision.useSymmetricBlink = appState.useSymmetricBlink
            vision.smoothingAmount = Float(appState.smoothingAmount)
            vision.eyeSmoothing = Float(appState.eyeSmoothing)
            vision.mouthSmoothing = Float(appState.mouthSmoothing)
            vision.handSmoothing = Float(appState.handSmoothing)
            vision.expressionSensitivity = Float(appState.expressionSensitivity)
            vision.isHandTrackingEnabled = appState.isHandTrackingEnabled
            try? vision.start()
            tracker = vision
        }

        // Set up renderer based on selected type
        switch appState.rendererType {
        case .mock:
            renderer = MockRenderer()

        case .vrm:
            let vrmRenderer = VRMAvatarRenderer()
            vrmRenderer.mirrorMode = appState.useMirrorMode
            vrmRenderer.headSensitivity = Float(appState.headSensitivity)
            vrmRenderer.backgroundMode = appState.backgroundMode
            vrmRenderer.backgroundColor = appState.backgroundColor
            vrmRenderer.backgroundImageURL = appState.backgroundImageURL
            vrmRenderer.cameraZoom = Float(appState.cameraZoom)
            vrmRenderer.cameraOrbit = Float(appState.cameraOrbit * .pi / 180.0)
            vrmRenderer.cameraHeightOffset = Float(appState.cameraHeightOffset)
            renderer = vrmRenderer
            // Use user-selected model or fall back to bundled default
            let modelURL = appState.avatarModelURL
                ?? Bundle.main.url(forResource: "default_avatar", withExtension: "vrm")
            if let modelURL {
                isModelLoading = true
                modelLoadError = nil
                Task {
                    do {
                        try await vrmRenderer.loadModel(from: modelURL)
                        self.isModelLoading = false
                        logger.info("VRM model loaded: \(modelURL.lastPathComponent)")
                    } catch {
                        self.isModelLoading = false
                        self.modelLoadError = error.localizedDescription
                        logger.error("Failed to load VRM model: \(error.localizedDescription)")
                    }
                }
            } else {
                modelLoadError = "No avatar model found"
                logger.warning("No avatar model found — VRM renderer will not produce frames until a model is loaded")
            }

        case .pixel:
            let pixelRenderer = PixelAvatarRenderer()
            pixelRenderer.mirrorMode = appState.useMirrorMode
            pixelRenderer.headTiltSensitivity = Float(appState.pixelHeadTiltSensitivity)
            pixelRenderer.eyeBlinkSensitivity = Float(appState.pixelEyeBlinkSensitivity)
            pixelRenderer.mouthSensitivity = Float(appState.pixelMouthSensitivity)
            pixelRenderer.eyeGazeSensitivity = Float(appState.pixelEyeGazeSensitivity)
            pixelRenderer.expressionSensitivity = Float(appState.expressionSensitivity)
            pixelRenderer.manualOverride = appState.pixelManualOverride
            pixelRenderer.manualHeadTilt = appState.pixelManualHeadTilt
            pixelRenderer.manualEyes = appState.pixelManualEyes
            pixelRenderer.manualMouth = appState.pixelManualMouth
            pixelRenderer.manualExpression = appState.pixelManualExpression
            pixelRenderer.mouthHeightOffset = Float(appState.mouthHeightOffset)
            pixelRenderer.cameraZoom = Float(appState.cameraZoom)
            pixelRenderer.cameraHeightOffset = Float(appState.cameraHeightOffset)
            pixelRenderer.backgroundMode = appState.backgroundMode
            pixelRenderer.backgroundColor = appState.backgroundColor
            pixelRenderer.backgroundImageURL = appState.backgroundImageURL
            renderer = pixelRenderer

            // Use user-selected sprite directory, bundled default, or repo fallback
            let spriteURL = appState.spriteDirectoryURL
                ?? Self.findDefaultSpriteDirectory()
            isModelLoading = true
            modelLoadError = nil
            Task {
                do {
                    try await pixelRenderer.loadModel(from: spriteURL)
                    self.isModelLoading = false
                    logger.info("Pixel sprites loaded from: \(spriteURL.path)")
                } catch {
                    self.isModelLoading = false
                    self.modelLoadError = error.localizedDescription
                    logger.error("Failed to load pixel sprites: \(error.localizedDescription)")
                }
            }

        case .procedural:
            let proceduralRenderer = ProceduralAvatarRenderer()
            configureProceduralRenderer(proceduralRenderer, from: appState)
            renderer = proceduralRenderer
            isModelLoading = false
            modelLoadError = nil
        }

        // Set up camera frame callback
        let frameTracker = tracker
        let useMockTracker = appState.useMockTracker
        cameraManager.onFrame = { [weak self, weak appState] pixelBuffer, timestamp in
            guard let self, let appState else { return }

            // Process tracking on the capture queue to keep Vision work off MainActor.
            let trackedData: BlendshapeData? = if !useMockTracker, let tracker = frameTracker {
                tracker.processFrame(pixelBuffer, timestamp: timestamp)
            } else {
                nil
            }

            Task { @MainActor in
                guard self.isRunning else { return }
                self.latestCameraFrame = pixelBuffer

                if var data = trackedData {
                    data = self.applyTrackingStabilization(to: data, appState: appState)
                    self.applyGlobalBlinks(to: &data, appState: appState)
                    appState.latestBlendshapes = data
                    appState.isFaceDetected = data.isFaceDetected
                    self.renderer?.updateBlendshapes(data)
                }
            }
        }

        // Notify extension and connect sink before opening physical camera capture.
        // This prevents CMIO device filtering from hiding our own virtual camera
        // in the producer process on some macOS builds.
        VirtualCameraTelemetry.resetAll()
        extensionBridge.startStreaming()
        sinkStreamManager.connect()

        // Start camera if not using mock tracker (mock generates its own data)
        if appState.useRealCameraPassthrough || !appState.useMockTracker {
            cameraManager.setFillLightEnabled(appState.useCameraFillLight)
            try? cameraManager.startCapture()
            isCameraCapturing = cameraManager.isCapturing
        }

        // Start render loop
        fallbackPool = PixelBufferHelpers.createPool()
        fallbackFrameNumber = 0
        renderLogCounter = 0
        startRenderLoop(appState: appState)

        // Start audio if needed
        audioManager.refreshDevices()
        audioManager.selectedDeviceID = appState.selectedAudioDeviceID
        audioManager.sensitivity = Float(appState.audioMouthSensitivity)
        if appState.useAudioDrivenMouth || appState.useAudioMouthFallback {
            requestMicrophoneAndStartAudio(logDenied: true)
        }

        isRunning = true
        let rendererName = String(describing: type(of: self.renderer))
        let trackerName = String(describing: type(of: self.tracker))
        logger.info("Pipeline started — renderer=\(rendererName), tracker=\(trackerName)")
    }

    /// Loads or reloads an avatar model/sprites into the active renderer.
    func loadAvatarModel(from url: URL) async throws {
        guard let renderer else {
            logger.warning("Cannot load model — no active renderer")
            return
        }
        modelLoadError = nil
        isModelLoading = true
        do {
            try await renderer.loadModel(from: url)
            isModelLoading = false
            modelLoadError = nil
            logger.info("Model reloaded: \(url.lastPathComponent)")
        } catch {
            isModelLoading = false
            modelLoadError = error.localizedDescription
            throw error
        }
    }

    /// Stops the full pipeline.
    func stop() {
        guard isRunning else { return }
        logger.info("Stopping pipeline...")

        renderTimer?.invalidate()
        renderTimer = nil
        tracker?.stop()
        tracker = nil
        audioManager.stop()
        cameraManager.stopCapture()
        cameraManager.onFrame = nil
        latestCameraFrame = nil
        resetTrackingStabilizationState()
        fallbackPool = nil
        fallbackFrameNumber = 0
        renderLogCounter = 0
        isCameraCapturing = false
        extensionBridge.stopStreaming()
        sinkStreamManager.disconnect()
        renderer?.cleanup()
        renderer = nil
        previewImage = nil
        isRunning = false

        logger.info("Pipeline stopped")
    }

    // MARK: - Render Loop

    private func startRenderLoop(appState: AppState) {
        let interval = 1.0 / Double(ParvitarConstants.defaultFPS)
        // Use common run loop modes so frame delivery continues during
        // event-tracking interactions (for example dragging sliders).
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.renderFrame(appState: appState)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    private func renderFrame(appState: AppState) {
        guard isRunning else { return }

        // Re-apply blinks every frame to ensure artificial/symmetric blink
        // works even if camera tracking is slow or if they were toggled.
        var processedData = appState.latestBlendshapes
        applyGlobalBlinks(to: &processedData, appState: appState)
        applyAudioMouth(to: &processedData, appState: appState)
        renderer?.updateBlendshapes(processedData)

        // Hard safety rule: virtual camera output is never raw physical camera.
        // If renderer can't produce a frame, emit generated fallback pattern.
        guard let virtualOutputBuffer = renderer?.renderFrame() ?? nextFallbackVirtualFrame() else {
            return
        }

        let previewBuffer: CVPixelBuffer = if appState.useRealCameraPassthrough {
            latestCameraFrame ?? virtualOutputBuffer
        } else {
            virtualOutputBuffer
        }

        // Update local preview image (may be passthrough when enabled).
        updatePreviewImage(from: previewBuffer)

        // Send avatar/fallback only to virtual camera sink.
        sinkStreamManager.sendFrame(virtualOutputBuffer)

        // Update stats
        appState.recordFrame()

        renderLogCounter &+= 1
        if renderLogCounter.isMultiple(of: UInt64(ParvitarConstants.defaultFPS * 2)) {
            let sinkConnected = sinkStreamManager.isConnected
            let framesSent = sinkStreamManager.framesSent
            let rendererType = appState.rendererType.rawValue
            let handCount = (processedData.leftHand.isDetected ? 1 : 0)
                + (processedData.rightHand.isDetected ? 1 : 0)
            let gestureSummary = processedData.gestures.map(\.rawValue).sorted().joined(separator: ",")
            let previewMode = appState.useRealCameraPassthrough ? "camera" : "virtual"
            let modeSummary =
                "Output mode=virtual, previewMode=\(previewMode), rendererType=\(rendererType), " +
                "sinkConnected=\(sinkConnected), framesSent=\(framesSent), " +
                "faceDetected=\(processedData.isFaceDetected), hands=\(handCount), gestures=\(gestureSummary)"
            logger.info(
                "\(modeSummary, privacy: .public)"
            )
        }
    }

    private func updatePreviewImage(from pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        previewImage = NSImage(
            cgImage: cgImage,
            size: NSSize(
                width: CGFloat(CVPixelBufferGetWidth(pixelBuffer)),
                height: CGFloat(CVPixelBufferGetHeight(pixelBuffer))
            )
        )
    }

    private func nextFallbackVirtualFrame() -> CVPixelBuffer? {
        guard let pool = fallbackPool ?? PixelBufferHelpers.createPool() else {
            return nil
        }
        fallbackPool = pool
        guard let pixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else {
            return nil
        }
        PixelBufferHelpers.generateTestPattern(
            pixelBuffer: pixelBuffer,
            frameNumber: fallbackFrameNumber
        )
        fallbackFrameNumber &+= 1
        return pixelBuffer
    }

    // MARK: - Sprite Directory Resolution

    /// Finds the default sprite directory, checking multiple locations.
    private static func findDefaultSpriteDirectory() -> URL {
        // 1. Bundled in DefaultSprites subdirectory
        if let url = Bundle.main.url(
            forResource: "base", withExtension: "png", subdirectory: "DefaultSprites"
        ) {
            return url.deletingLastPathComponent()
        }

        // 2. Flat in bundle Resources (happens with /Applications copy)
        if let url = Bundle.main.url(forResource: "base", withExtension: "png") {
            return url.deletingLastPathComponent()
        }

        // 3. Development fallback: sprite-variants in repo root
        let repoSprites = URL(
            fileURLWithPath: Bundle.main.bundlePath,
            isDirectory: true
        )
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("sprite-variants", isDirectory: true)
        if FileManager.default.fileExists(atPath: repoSprites.appendingPathComponent("base.png").path) {
            return repoSprites
        }

        // Last resort: return bundle resource URL
        return Bundle.main.resourceURL ?? URL(fileURLWithPath: "/tmp")
    }
}
