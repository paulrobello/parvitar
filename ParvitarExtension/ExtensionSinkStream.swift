// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreMedia
@preconcurrency import CoreMediaIO
import Darwin
import Foundation
import os
import QuartzCore

/// The sink stream that receives frames from the main Parvitar app.
final class ExtensionSinkStream: NSObject, CMIOExtensionStreamSource {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ExtensionSinkStream"
    )

    private let formatDescription: CMFormatDescription
    lazy var stream: CMIOExtensionStream = .init(
        localizedName: "Parvitar Sink",
        streamID: ParvitarConstants.sinkStreamUUID,
        direction: .sink,
        clockType: .hostTime,
        source: self
    )

    /// Callback invoked when a frame is received from the main app.
    var onFrameReceived: ((CMSampleBuffer) -> Void)?
    private var activeClient: CMIOExtensionClient?
    private var isStreaming = false
    private var isProducerStreaming = true
    private var receivedFrameCount: UInt64 = 0
    private var consumeErrorCount: UInt64 = 0
    private var lastTelemetryFlushTime: TimeInterval = 0

    override init() {
        var formatDesc: CMFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: CMVideoCodecType(ParvitarConstants.pixelFormat),
            width: ParvitarConstants.defaultWidth,
            height: ParvitarConstants.defaultHeight,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )
        guard let formatDesc else {
            fatalError("Failed to create sink stream format description")
        }
        formatDescription = formatDesc

        super.init()

        logger.info("Sink stream initialized")
    }

    // MARK: - CMIOExtensionStreamSource

    var formats: [CMIOExtensionStreamFormat] {
        [
            CMIOExtensionStreamFormat(
                formatDescription: formatDescription,
                maxFrameDuration: CMTime(value: 1, timescale: ParvitarConstants.defaultFPS),
                minFrameDuration: CMTime(value: 1, timescale: ParvitarConstants.defaultFPS),
                validFrameDurations: nil
            )
        ]
    }

    var activeFormatIndex: Int {
        0
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        [.streamActiveFormatIndex, .streamFrameDuration, .streamSinkBufferQueueSize,
         .streamSinkBuffersRequiredForStartup, .streamSinkBufferUnderrunCount,
         .streamSinkEndOfData]
    }

    func streamProperties(
        forProperties properties: Set<CMIOExtensionProperty>
    ) throws -> CMIOExtensionStreamProperties {
        let streamProperties = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) {
            streamProperties.activeFormatIndex = 0
        }
        if properties.contains(.streamFrameDuration) {
            streamProperties.frameDuration = CMTime(
                value: 1,
                timescale: ParvitarConstants.defaultFPS
            )
        }
        if properties.contains(.streamSinkBufferQueueSize) {
            streamProperties.sinkBufferQueueSize = 4
        }
        if properties.contains(.streamSinkBuffersRequiredForStartup) {
            streamProperties.sinkBuffersRequiredForStartup = 1
        }
        return streamProperties
    }

    func setStreamProperties(
        _: CMIOExtensionStreamProperties
    ) throws {
        // Accept property changes
    }

    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        guard isAuthorizedProducer(client) else {
            let signingID = client.signingID ?? "unknown"
            logger.error(
                "Rejected sink producer client: signingID=\(signingID, privacy: .public), pid=\(client.pid)"
            )
            return false
        }
        activeClient = client
        let signingID = client.signingID ?? "unknown"
        logger.info("Sink stream authorized for client: signingID=\(signingID, privacy: .public), pid=\(client.pid)")
        return true
    }

    func startStream() throws {
        isStreaming = true
        receivedFrameCount = 0
        consumeErrorCount = 0
        lastTelemetryFlushTime = 0
        guard let client = activeClient else {
            logger.warning("Sink stream started without an authorized client")
            return
        }
        let signingID = client.signingID ?? "unknown"
        logger.info("Sink stream started for client: \(signingID, privacy: .public)")
        persistTelemetryIfNeeded(force: true)
        pollForSampleBuffer(from: client)
    }

    func stopStream() throws {
        isStreaming = false
        activeClient = nil
        logger.info("Sink stream stopped")
        persistTelemetryIfNeeded(force: true)
    }

    /// Enables or disables ingestion of producer frames.
    func setProducerStreaming(_ enabled: Bool) {
        isProducerStreaming = enabled
        logger.info("Sink producer streaming changed: \(enabled)")
    }

    // MARK: - Sink Consumer

    /// Polls for a sample buffer from a connected client and forwards it.
    func pollForSampleBuffer(from client: CMIOExtensionClient) {
        guard isStreaming else { return }
        stream.consumeSampleBuffer(from: client) { [weak self] sampleBuffer, _, _, _, error in
            guard let self else { return }
            if let error {
                self.consumeErrorCount &+= 1
                if self.consumeErrorCount <= 3 || self.consumeErrorCount.isMultiple(of: 60) {
                    logger.error(
                        "Sink consume error #\(self.consumeErrorCount): \(error.localizedDescription, privacy: .public)"
                    )
                    self.persistTelemetryIfNeeded(force: false)
                }
                // Keep polling on transient errors so a brief producer hiccup does not stall the sink.
                guard self.isStreaming else { return }
                self.pollForSampleBuffer(from: client)
                return
            }
            if let sampleBuffer {
                self.receivedFrameCount &+= 1
                let logInterval = UInt64(ParvitarConstants.defaultFPS * 2)
                if self.receivedFrameCount.isMultiple(of: logInterval) {
                    logger.info("Sink frames received=\(self.receivedFrameCount)")
                }
                if self.isProducerStreaming {
                    self.onFrameReceived?(sampleBuffer)
                }
            }
            guard self.isStreaming else { return }
            self.pollForSampleBuffer(from: client)
        }
    }

    private func isAuthorizedProducer(_ client: CMIOExtensionClient) -> Bool {
        let rawSigningID = client.signingID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let signingID = rawSigningID.lowercased()

        if !signingID.isEmpty, signingID != "unknown" {
            let appBundleID = ParvitarConstants.appBundleID.lowercased()
            if signingID == appBundleID || signingID.hasSuffix(".\(appBundleID)") {
                return true
            }

            return false
        }

        // Some macOS builds report the producer signing ID as "unknown".
        // Fall back to validating the running producer process path/bundle id.
        if isKnownParvitarProducerProcess(pid: client.pid) {
            return true
        }

        #if DEBUG
            logger.warning(
                "Sink client unresolved signingID=\(rawSigningID, privacy: .public), pid=\(client.pid); allowing DEBUG"
            )
            return true
        #else
            return false
        #endif
    }

    private func isKnownParvitarProducerProcess(pid: pid_t) -> Bool {
        guard pid > 0 else {
            return false
        }

        let bufferSize = 4096
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let pathLength = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard pathLength > 0 else {
            return false
        }

        let executablePath = String(cString: buffer)
        guard !executablePath.isEmpty else {
            return false
        }

        guard let appRange = executablePath.range(of: ".app/") else {
            return false
        }

        let appPath = String(executablePath[..<appRange.upperBound].dropLast())
        guard let bundle = Bundle(path: appPath),
              let bundleIdentifier = bundle.bundleIdentifier
        else {
            return false
        }

        if bundleIdentifier.caseInsensitiveCompare(ParvitarConstants.appBundleID) == .orderedSame {
            return true
        }

        return false
    }

    private func persistTelemetryIfNeeded(force: Bool) {
        let now = CACurrentMediaTime()
        if !force, now - lastTelemetryFlushTime < 1.0 {
            return
        }
        lastTelemetryFlushTime = now
        VirtualCameraTelemetry.updateExtensionConsumeErrors(consumeErrorCount)
    }
}
