// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreImage
import CoreMedia
import CoreMediaIO
import CoreVideo
import Foundation
import os
import QuartzCore

/// The source stream that serves video frames to client applications (Teams, FaceTime, etc.).
final class ExtensionSourceStream: NSObject, CMIOExtensionStreamSource {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ExtensionSourceStream"
    )

    private let stateLock = NSLock()
    private var _isStreaming = false
    private var activeConsumerCount = 0
    private var isProducerStreaming = true
    private var outputTimer: DispatchSourceTimer?
    private var frameCount: UInt64 = 0
    private var receivedSinkFrameCount: UInt64 = 0
    private var sentFrameCount: UInt64 = 0
    private var latestPixelBuffer: CVPixelBuffer?
    private var latestSinkFrameTime: TimeInterval = 0
    private var bufferPool: CVPixelBufferPool?
    private var outputProfile: VirtualCameraOutputProfile
    private var fallbackMode: VirtualCameraFallbackMode = .bars
    private var fallbackImageURL: URL?
    private var fallbackImage: CIImage?
    private var fallbackBarsFrameCount: UInt64 = 0
    private var fallbackImageFrameCount: UInt64 = 0
    private var lastTelemetryFlushTime: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []

    private let sinkFrameTimeout: TimeInterval = 0.5
    private let fallbackContext = CIContext()
    private let fallbackColorSpace = CGColorSpaceCreateDeviceRGB()
    private let outputFormats: [(profile: VirtualCameraOutputProfile, description: CMFormatDescription)]

    lazy var stream: CMIOExtensionStream = .init(
        localizedName: "Parvitar Video",
        streamID: ParvitarConstants.sourceStreamUUID,
        direction: .source,
        clockType: .hostTime,
        source: self
    )

    override init() {
        outputFormats = VirtualCameraOutputProfile.allCases.compactMap { profile in
            guard let description = Self.createFormatDescription(width: profile.width, height: profile.height) else {
                return nil
            }
            return (profile, description)
        }
        guard outputFormats.count == VirtualCameraOutputProfile.allCases.count else {
            fatalError("Failed to create one or more source stream format descriptions")
        }

        outputProfile = VirtualCameraOutputSettings.loadProfile()
        bufferPool = PixelBufferHelpers.createPool(
            width: outputProfile.width,
            height: outputProfile.height
        )

        super.init()

        refreshFallbackConfiguration(force: true)
        setupObservers()

        logger.info("Source stream initialized")
        logger.info("Source profile=\(self.outputProfile.rawValue, privacy: .public), fps=\(self.outputProfile.framesPerSecond)")
        logger.info("Source dimensions=\(self.outputProfile.width)x\(self.outputProfile.height)")
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    // MARK: - CMIOExtensionStreamSource

    var formats: [CMIOExtensionStreamFormat] {
        outputFormats.map { entry in
            CMIOExtensionStreamFormat(
                formatDescription: entry.description,
                maxFrameDuration: CMTime(value: 1, timescale: entry.profile.framesPerSecond),
                minFrameDuration: CMTime(value: 1, timescale: entry.profile.framesPerSecond),
                validFrameDurations: nil
            )
        }
    }

    var activeFormatIndex: Int {
        stateLock.lock()
        let profile = outputProfile
        stateLock.unlock()
        return indexForProfile(profile)
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        [.streamActiveFormatIndex, .streamFrameDuration]
    }

    func streamProperties(
        forProperties properties: Set<CMIOExtensionProperty>
    ) throws -> CMIOExtensionStreamProperties {
        let streamProperties = CMIOExtensionStreamProperties(dictionary: [:])

        stateLock.lock()
        let profile = outputProfile
        stateLock.unlock()

        if properties.contains(.streamActiveFormatIndex) {
            streamProperties.activeFormatIndex = indexForProfile(profile)
        }
        if properties.contains(.streamFrameDuration) {
            streamProperties.frameDuration = CMTime(value: 1, timescale: profile.framesPerSecond)
        }
        return streamProperties
    }

    func setStreamProperties(_ properties: CMIOExtensionStreamProperties) throws {
        guard let requestedIndex = properties.activeFormatIndex else { return }
        guard outputFormats.indices.contains(requestedIndex) else { return }
        let requestedProfile = outputFormats[requestedIndex].profile
        applyOutputProfile(requestedProfile, sourceLabel: "client")
        VirtualCameraOutputSettings.saveProfile(requestedProfile)
    }

    func authorizedToStartStream(for _: CMIOExtensionClient) -> Bool {
        true
    }

    func startStream() throws {
        var shouldStartTimer = false
        var currentClientCount = 0
        var currentProfile = VirtualCameraOutputProfile.hd720p30

        stateLock.lock()
        activeConsumerCount += 1
        currentClientCount = activeConsumerCount

        if activeConsumerCount == 1 {
            _isStreaming = true
            frameCount = 0
            receivedSinkFrameCount = 0
            sentFrameCount = 0
            fallbackBarsFrameCount = 0
            fallbackImageFrameCount = 0
            latestPixelBuffer = nil
            latestSinkFrameTime = 0
            lastTelemetryFlushTime = 0
            shouldStartTimer = true
            currentProfile = outputProfile
        }
        stateLock.unlock()

        if shouldStartTimer {
            startOutputTimer(framesPerSecond: currentProfile.framesPerSecond)
            logger.info("Source stream started, clients=\(currentClientCount)")
            ParvitarNotification.post(ParvitarNotification.clientConnected)
            persistTelemetryIfNeeded(force: true)
            return
        }

        logger.info("Additional source client connected, clients=\(currentClientCount)")
    }

    func stopStream() throws {
        var shouldStopTimer = false
        var remainingClients = 0

        stateLock.lock()
        if activeConsumerCount > 0 {
            activeConsumerCount -= 1
        }
        remainingClients = activeConsumerCount

        if activeConsumerCount == 0 {
            _isStreaming = false
            latestPixelBuffer = nil
            latestSinkFrameTime = 0
            shouldStopTimer = true
        }
        stateLock.unlock()

        if shouldStopTimer {
            stopOutputTimer()
            logger.info("Source stream stopped")
            ParvitarNotification.post(ParvitarNotification.clientDisconnected)
            persistTelemetryIfNeeded(force: true)
            return
        }

        logger.info("Source stream client disconnected, remainingClients=\(remainingClients)")
    }

    // MARK: - Producer Control

    /// Enables or disables acceptance of producer frames from the sink stream.
    func setProducerStreaming(_ enabled: Bool) {
        var changed = false

        stateLock.lock()
        if isProducerStreaming != enabled {
            changed = true
            isProducerStreaming = enabled
            if !enabled {
                latestPixelBuffer = nil
                latestSinkFrameTime = 0
            }
        }
        stateLock.unlock()

        guard changed else { return }
        logger.info("Producer streaming changed: \(enabled)")
    }

    // MARK: - Frame Delivery

    /// Enqueues a sample buffer from the sink stream for delivery to source clients.
    func enqueue(_ sampleBuffer: CMSampleBuffer) {
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        stateLock.lock()
        guard _isStreaming, isProducerStreaming else {
            stateLock.unlock()
            return
        }
        latestPixelBuffer = imageBuffer
        latestSinkFrameTime = CACurrentMediaTime()
        receivedSinkFrameCount &+= 1
        let receivedCount = receivedSinkFrameCount
        let framesPerSecond = outputProfile.framesPerSecond
        stateLock.unlock()

        let logInterval = UInt64(max(framesPerSecond, 1) * 2)
        if receivedCount.isMultiple(of: logInterval) {
            logger.info("Source received sink frames=\(receivedCount)")
        }
    }

    // MARK: - Output Scheduler

    private func startOutputTimer(framesPerSecond: Int32) {
        stopOutputTimer()

        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(Int(1000 / max(framesPerSecond, 1)))
        )
        timer.setEventHandler { [weak self] in
            self?.sendNextFrame()
        }
        timer.resume()
        outputTimer = timer
    }

    private func stopOutputTimer() {
        outputTimer?.cancel()
        outputTimer = nil
    }

    private func sendNextFrame() {
        let now = CACurrentMediaTime()
        var pixelBuffer: CVPixelBuffer?
        var frameSourceLabel = "sink"
        var selectedProfile = VirtualCameraOutputProfile.hd720p30
        var fallbackModeSnapshot = VirtualCameraFallbackMode.bars
        var fallbackImageSnapshot: CIImage?
        var pool: CVPixelBufferPool?

        stateLock.lock()
        guard _isStreaming else {
            stateLock.unlock()
            return
        }

        selectedProfile = outputProfile
        fallbackModeSnapshot = fallbackMode
        fallbackImageSnapshot = fallbackImage
        pool = bufferPool

        if let latestPixelBuffer, now - latestSinkFrameTime <= sinkFrameTimeout {
            pixelBuffer = latestPixelBuffer
        } else {
            latestPixelBuffer = nil
            latestSinkFrameTime = 0
        }
        stateLock.unlock()

        guard let pool else { return }

        if let sinkPixelBuffer = pixelBuffer {
            pixelBuffer = prepareOutputPixelBuffer(
                from: sinkPixelBuffer,
                targetProfile: selectedProfile,
                pool: pool
            )
        } else {
            guard let fallbackOutput = makeFallbackOutput(
                mode: fallbackModeSnapshot,
                image: fallbackImageSnapshot,
                pool: pool
            ) else { return }
            pixelBuffer = fallbackOutput.pixelBuffer
            frameSourceLabel = fallbackOutput.sourceLabel
        }

        guard let pixelBuffer else { return }

        let timestamp = CMTime(value: Int64(frameCount), timescale: selectedProfile.framesPerSecond)
        guard let sampleBuffer = PixelBufferHelpers.createSampleBuffer(
            from: pixelBuffer,
            timestamp: timestamp,
            durationTimescale: selectedProfile.framesPerSecond
        ) else { return }

        stream.send(
            sampleBuffer,
            discontinuity: [],
            hostTimeInNanoseconds: UInt64(CMClockGetTime(CMClockGetHostTimeClock()).seconds * 1_000_000_000)
        )

        frameCount &+= 1
        sentFrameCount &+= 1
        let logInterval = UInt64(max(selectedProfile.framesPerSecond, 1) * 2)
        if sentFrameCount.isMultiple(of: logInterval) {
            logger.info("Source sent frames=\(self.sentFrameCount), source=\(frameSourceLabel, privacy: .public)")
            persistTelemetryIfNeeded(force: false)
        }
    }

    private func prepareOutputPixelBuffer(
        from sourcePixelBuffer: CVPixelBuffer,
        targetProfile: VirtualCameraOutputProfile,
        pool: CVPixelBufferPool
    ) -> CVPixelBuffer? {
        let sourceWidth = CVPixelBufferGetWidth(sourcePixelBuffer)
        let sourceHeight = CVPixelBufferGetHeight(sourcePixelBuffer)
        let targetWidth = Int(targetProfile.width)
        let targetHeight = Int(targetProfile.height)

        if sourceWidth == targetWidth, sourceHeight == targetHeight {
            return sourcePixelBuffer
        }

        guard let scaledPixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else {
            return nil
        }

        let image = CIImage(cvPixelBuffer: sourcePixelBuffer)
        let scaleX = CGFloat(targetWidth) / max(CGFloat(sourceWidth), 1)
        let scaleY = CGFloat(targetHeight) / max(CGFloat(sourceHeight), 1)
        let scaled = image.transformed(by: .init(scaleX: scaleX, y: scaleY))

        fallbackContext.render(
            scaled,
            to: scaledPixelBuffer,
            bounds: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
            colorSpace: fallbackColorSpace
        )
        return scaledPixelBuffer
    }

    private func makeFallbackOutput(
        mode: VirtualCameraFallbackMode,
        image: CIImage?,
        pool: CVPixelBufferPool
    ) -> (pixelBuffer: CVPixelBuffer, sourceLabel: String)? {
        guard let fallbackPixelBuffer = PixelBufferHelpers.createPixelBuffer(from: pool) else {
            return nil
        }

        if mode == .image, let image, renderFallbackImage(image, into: fallbackPixelBuffer) {
            incrementFallbackFrameCount(image: true)
            return (fallbackPixelBuffer, "fallback-image")
        }

        PixelBufferHelpers.generateTestPattern(pixelBuffer: fallbackPixelBuffer, frameNumber: frameCount)
        incrementFallbackFrameCount(image: false)
        return (fallbackPixelBuffer, "fallback-bars")
    }

    private func incrementFallbackFrameCount(image: Bool) {
        stateLock.lock()
        if image {
            fallbackImageFrameCount &+= 1
        } else {
            fallbackBarsFrameCount &+= 1
        }
        stateLock.unlock()
    }

    // MARK: - Settings & Notifications

    private func setupObservers() {
        observers.append(
            ParvitarNotification.observe(ParvitarNotification.fallbackConfigChanged) { [weak self] in
                self?.refreshFallbackConfiguration(force: true)
            }
        )
        observers.append(
            ParvitarNotification.observe(ParvitarNotification.outputProfileChanged) { [weak self] in
                guard let self else { return }
                let nextProfile = VirtualCameraOutputSettings.loadProfile()
                self.applyOutputProfile(nextProfile, sourceLabel: "notification")
            }
        )
    }

    private func refreshFallbackConfiguration(force: Bool) {
        let nextMode = VirtualCameraFallbackSettings.loadMode()
        let nextImageURL = VirtualCameraFallbackSettings.loadImageURL()
        let nextImage = nextImageURL.flatMap { CIImage(contentsOf: $0) }

        var changed = force
        stateLock.lock()
        if fallbackMode != nextMode || fallbackImageURL?.path != nextImageURL?.path {
            changed = true
        }
        fallbackMode = nextMode
        fallbackImageURL = nextImageURL
        fallbackImage = nextImage
        stateLock.unlock()

        guard changed else { return }

        let imageLabel = nextImageURL?.lastPathComponent ?? "none"
        logger.info(
            "Fallback config updated: mode=\(nextMode.rawValue, privacy: .public), image=\(imageLabel, privacy: .public)"
        )
    }

    private func applyOutputProfile(_ profile: VirtualCameraOutputProfile, sourceLabel: String) {
        guard let nextPool = PixelBufferHelpers.createPool(width: profile.width, height: profile.height) else {
            logger.error("Failed to allocate buffer pool for profile \(profile.rawValue, privacy: .public)")
            return
        }

        var changed = false
        var shouldRestartTimer = false

        stateLock.lock()
        if outputProfile != profile {
            changed = true
            outputProfile = profile
            bufferPool = nextPool
            shouldRestartTimer = _isStreaming
        }
        stateLock.unlock()

        guard changed else { return }

        if shouldRestartTimer {
            startOutputTimer(framesPerSecond: profile.framesPerSecond)
        }

        logger.info("Output profile updated from \(sourceLabel, privacy: .public): \(profile.rawValue, privacy: .public)")
        logger.info("Output profile dimensions: \(profile.width)x\(profile.height) @ \(profile.framesPerSecond) fps")
    }

    private func persistTelemetryIfNeeded(force: Bool) {
        let now = CACurrentMediaTime()
        var bars: UInt64 = 0
        var image: UInt64 = 0
        var shouldPersist = force

        stateLock.lock()
        if !force, now - lastTelemetryFlushTime >= 1.0 {
            shouldPersist = true
        }
        if shouldPersist {
            lastTelemetryFlushTime = now
            bars = fallbackBarsFrameCount
            image = fallbackImageFrameCount
        }
        stateLock.unlock()

        guard shouldPersist else { return }
        VirtualCameraTelemetry.updateExtensionFallbackStats(bars: bars, image: image)
    }

    // MARK: - Helpers

    private static func createFormatDescription(width: Int32, height: Int32) -> CMFormatDescription? {
        var formatDescription: CMFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: CMVideoCodecType(ParvitarConstants.pixelFormat),
            width: width,
            height: height,
            extensions: nil,
            formatDescriptionOut: &formatDescription
        )
        return formatDescription
    }

    private func indexForProfile(_ profile: VirtualCameraOutputProfile) -> Int {
        outputFormats.firstIndex(where: { $0.profile == profile }) ?? 0
    }

    private func renderFallbackImage(_ image: CIImage, into pixelBuffer: CVPixelBuffer) -> Bool {
        let targetWidth = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let targetHeight = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        guard targetWidth > 0, targetHeight > 0 else { return false }

        let extent = image.extent.integral
        guard extent.width > 0, extent.height > 0 else { return false }

        let scale = min(targetWidth / extent.width, targetHeight / extent.height)
        let normalized = image.transformed(
            by: .init(translationX: -extent.origin.x, y: -extent.origin.y)
        )
        let scaled = normalized.transformed(by: .init(scaleX: scale, y: scale))
        let xOffset = (targetWidth - extent.width * scale) * 0.5
        let yOffset = (targetHeight - extent.height * scale) * 0.5
        let positioned = scaled.transformed(by: .init(translationX: xOffset, y: yOffset))

        PixelBufferHelpers.fill(pixelBuffer: pixelBuffer, red: 0, green: 0, blue: 0, alpha: 255)
        fallbackContext.render(
            positioned,
            to: pixelBuffer,
            bounds: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
            colorSpace: fallbackColorSpace
        )
        return true
    }
}
