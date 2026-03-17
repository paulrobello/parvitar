// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AVFoundation
import CoreAudioTypes
import CoreMedia
import CoreMediaIO
import CoreVideo
import Foundation
import os

private func sinkQueueAlteredCallback(
    _: CMIOStreamID,
    _: UnsafeMutableRawPointer?,
    _: UnsafeMutableRawPointer?
) {
    // Queue is polled from sendFrame; no-op callback.
}

/// Sends rendered frames to the camera extension via the CMIOExtension sink stream.
///
/// Uses the CoreMediaIO C API to discover the extension's sink stream and enqueue CMSampleBuffers.
@MainActor
final class SinkStreamManager: ObservableObject {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "SinkStreamManager"
    )

    @Published var isConnected = false
    @Published var framesSent: UInt64 = 0
    @Published var queueFullDropCount: UInt64 = 0
    @Published var enqueueErrorCount: UInt64 = 0
    @Published var adaptiveFrameStride: UInt = 1

    private var sinkDevice: CMIODeviceID?
    private var sinkStream: CMIOStreamID?
    private var sinkQueue: CMSimpleQueue?
    private var lastConnectAttempt = Date.distantPast
    private let reconnectInterval: TimeInterval = 1.0
    private var lastSentLogFrame: UInt64 = 0
    private var lastDeviceScanLog = Date.distantPast
    private var framesAttempted: UInt64 = 0
    private var adaptiveWindowAttempts: UInt64 = 0
    private var adaptiveWindowDrops: UInt64 = 0
    private let adaptiveWindowSize: UInt64 = .init(ParvitarConstants.defaultFPS)
    private let maxAdaptiveStride: UInt = 4
    private let adaptiveIncreaseDropRatio = 0.25
    private let adaptiveDecreaseDropRatio = 0.05
    private var lastTelemetryPersistTime = Date.distantPast

    /// Discovers and connects to the camera extension's sink stream.
    func connect() {
        lastConnectAttempt = Date()
        logger.info("Attempting to connect to camera extension sink stream...")
        disconnect()

        // Find the Parvitar device
        guard let deviceID = findParvitarDevice() else {
            logger.warning("Parvitar camera device not found")
            return
        }
        sinkDevice = deviceID

        // Find the sink stream on the device
        guard let streamID = findSinkStream(on: deviceID) else {
            logger.warning("Sink stream not found on Parvitar device")
            return
        }
        sinkStream = streamID

        let startStatus = CMIODeviceStartStream(deviceID, streamID)
        guard startStatus == noErr else {
            logger.error("Failed to start sink stream \(streamID): \(startStatus)")
            return
        }

        var queue: Unmanaged<CMSimpleQueue>?
        let queueStatus = CMIOStreamCopyBufferQueue(
            streamID,
            sinkQueueAlteredCallback,
            nil,
            &queue
        )
        guard queueStatus == noErr, let queue else {
            logger.error("Failed to copy sink buffer queue; status=\(queueStatus), queueNil=\(queue == nil)")
            _ = CMIODeviceStopStream(deviceID, streamID)
            return
        }
        sinkQueue = queue.takeRetainedValue()

        isConnected = true
        persistTelemetryIfNeeded(force: true)
        logger.info("Connected to sink stream: \(streamID), device: \(deviceID)")
    }

    /// Sends a pixel buffer to the extension via the sink stream.
    func sendFrame(_ pixelBuffer: CVPixelBuffer) {
        guard isConnected, let queue = sinkQueue else {
            if Date().timeIntervalSince(lastConnectAttempt) >= reconnectInterval {
                connect()
            }
            return
        }

        framesAttempted &+= 1
        persistTelemetryIfNeeded(force: false)

        if adaptiveFrameStride > 1 {
            let stride = UInt64(adaptiveFrameStride)
            if !framesAttempted.isMultiple(of: stride) {
                return
            }
        }

        adaptiveWindowAttempts &+= 1

        let timestamp = CMTime(
            value: Int64(framesSent),
            timescale: ParvitarConstants.defaultFPS
        )

        guard let sampleBuffer = PixelBufferHelpers.createSampleBuffer(
            from: pixelBuffer,
            timestamp: timestamp
        ) else {
            logger.warning("Failed to create sample buffer")
            return
        }

        let capacity = CMSimpleQueueGetCapacity(queue)
        let count = CMSimpleQueueGetCount(queue)
        guard count < capacity else {
            // Drop frame if queue is full to keep latency bounded.
            queueFullDropCount &+= 1
            adaptiveWindowDrops &+= 1
            evaluateAdaptiveStrideIfNeeded()
            return
        }

        let pointer = UnsafeMutableRawPointer(Unmanaged.passRetained(sampleBuffer).toOpaque())
        let enqueueStatus = CMSimpleQueueEnqueue(queue, element: pointer)
        if enqueueStatus == noErr {
            framesSent &+= 1
            evaluateAdaptiveStrideIfNeeded()
            let logInterval = UInt64(ParvitarConstants.defaultFPS * 2)
            if framesSent >= lastSentLogFrame + logInterval {
                lastSentLogFrame = framesSent
                logger.info("Sink frames sent=\(self.framesSent), queueCount=\(count), queueCapacity=\(capacity)")
                persistTelemetryIfNeeded(force: false)
            }
        } else {
            // Queue did not take ownership on failure.
            Unmanaged<CMSampleBuffer>.fromOpaque(pointer).release()
            enqueueErrorCount &+= 1
            evaluateAdaptiveStrideIfNeeded()
            logger.error("Failed to enqueue sample buffer: \(enqueueStatus)")
            persistTelemetryIfNeeded(force: false)
        }
    }

    /// Disconnects from the sink stream.
    func disconnect() {
        if let deviceID = sinkDevice, let streamID = sinkStream {
            let stopStatus = CMIODeviceStopStream(deviceID, streamID)
            if stopStatus != noErr {
                logger.debug("Stop stream returned: \(stopStatus)")
            }
        }
        sinkStream = nil
        sinkDevice = nil
        sinkQueue = nil
        lastSentLogFrame = 0
        isConnected = false
        persistTelemetryIfNeeded(force: true)
        logger.debug("Disconnected from sink stream")
    }

    private func evaluateAdaptiveStrideIfNeeded() {
        guard adaptiveWindowAttempts >= adaptiveWindowSize else {
            return
        }

        let dropRatio = Double(adaptiveWindowDrops) / Double(max(adaptiveWindowAttempts, 1))
        var nextStride = adaptiveFrameStride

        if dropRatio >= adaptiveIncreaseDropRatio, adaptiveFrameStride < maxAdaptiveStride {
            nextStride = adaptiveFrameStride + 1
        } else if dropRatio <= adaptiveDecreaseDropRatio, adaptiveFrameStride > 1 {
            nextStride = adaptiveFrameStride - 1
        }

        adaptiveWindowAttempts = 0
        adaptiveWindowDrops = 0

        guard nextStride != adaptiveFrameStride else { return }
        adaptiveFrameStride = nextStride
        logger.info("Adjusted sink adaptive stride to \(self.adaptiveFrameStride), dropRatio=\(dropRatio)")
        persistTelemetryIfNeeded(force: true)
    }

    private func persistTelemetryIfNeeded(force: Bool) {
        let now = Date()
        if !force, now.timeIntervalSince(lastTelemetryPersistTime) < 1.0 {
            return
        }
        lastTelemetryPersistTime = now
        VirtualCameraTelemetry.updateAppSinkStats(
            attempted: framesAttempted,
            sent: framesSent,
            queueDrops: queueFullDropCount,
            enqueueErrors: enqueueErrorCount,
            adaptiveStride: UInt64(max(adaptiveFrameStride, 1))
        )
    }

    // MARK: - Private Discovery

    private func makeGlobalPropertyAddress(
        selector: CMIOObjectPropertySelector
    ) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: selector,
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private func findParvitarDevice() -> CMIODeviceID? {
        if let translatedDevice = findDeviceByUID(ParvitarConstants.deviceUUID.uuidString),
           isParvitarDevice(deviceID: translatedDevice) {
            logger.info("Found Parvitar device by system UID translation: \(translatedDevice)")
            return translatedDevice
        }

        if let avDeviceUID = findParvitarUIDViaAVFoundation(),
           let translatedDevice = findDeviceByUID(avDeviceUID),
           isParvitarDevice(deviceID: translatedDevice) {
            logger.info(
                "Found Parvitar device by AVFoundation UID translation: \(translatedDevice), uid=\(avDeviceUID, privacy: .public)"
            )
            return translatedDevice
        }

        var property = makeGlobalPropertyAddress(
            selector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices)
        )

        var dataSize: UInt32 = 0
        var dataUsed: UInt32 = 0
        let sizeStatus = CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject),
            &property,
            0,
            nil,
            &dataSize
        )
        guard sizeStatus == noErr else {
            logger.error("Failed to query device list size: \(sizeStatus)")
            return nil
        }
        guard dataSize > 0 else {
            return nil
        }

        let deviceCount = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: deviceCount)
        let listStatus = CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &property,
            0,
            nil,
            dataSize,
            &dataUsed,
            &devices
        )
        guard listStatus == noErr else {
            logger.error("Failed to read device list: \(listStatus)")
            return nil
        }

        let shouldLogScan = Date().timeIntervalSince(lastDeviceScanLog) >= 5
        if shouldLogScan {
            lastDeviceScanLog = Date()
            logger.info("CMIO device scan count=\(devices.count)")
        }

        for device in devices {
            let uid = copyDeviceStringProperty(
                device: device,
                selector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID)
            )
            let name = copyDeviceStringProperty(
                device: device,
                selector: CMIOObjectPropertySelector(kCMIOObjectPropertyName)
            )

            if shouldLogScan {
                let uidText = uid ?? "<nil>"
                let nameText = name ?? "<nil>"
                logger.info("CMIO device id=\(device), name=\(nameText, privacy: .public), uid=\(uidText, privacy: .public)")
            }

            if let uid, uid.caseInsensitiveCompare(ParvitarConstants.deviceUUID.uuidString) == .orderedSame {
                logger.info("Found Parvitar device by UID: \(uid, privacy: .public)")
                return device
            }

            if let name, name.contains(ParvitarConstants.cameraDeviceName) {
                logger.info("Found Parvitar device by name: \(name, privacy: .public)")
                return device
            }
        }

        return nil
    }

    private func findDeviceByUID(_ uid: String) -> CMIODeviceID? {
        var property = makeGlobalPropertyAddress(
            selector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDeviceForUID)
        )

        var uidString: CFString = uid as CFString
        var translatedDevice = CMIODeviceID(kCMIODeviceUnknown)
        var dataUsed: UInt32 = 0

        let status = withUnsafeMutablePointer(to: &uidString) { uidPointer in
            withUnsafeMutablePointer(to: &translatedDevice) { devicePointer in
                var translation = AudioValueTranslation(
                    mInputData: UnsafeMutableRawPointer(uidPointer),
                    mInputDataSize: UInt32(MemoryLayout<CFString>.size),
                    mOutputData: UnsafeMutableRawPointer(devicePointer),
                    mOutputDataSize: UInt32(MemoryLayout<CMIODeviceID>.size)
                )
                return CMIOObjectGetPropertyData(
                    CMIOObjectID(kCMIOObjectSystemObject),
                    &property,
                    0,
                    nil,
                    UInt32(MemoryLayout<AudioValueTranslation>.size),
                    &dataUsed,
                    &translation
                )
            }
        }
        guard status == noErr else {
            logger.debug("DeviceForUID translation failed: \(status)")
            return nil
        }
        guard translatedDevice != CMIODeviceID(kCMIODeviceUnknown) else {
            return nil
        }
        return translatedDevice
    }

    private func isParvitarDevice(deviceID: CMIODeviceID) -> Bool {
        if let uid = copyDeviceStringProperty(
            device: deviceID,
            selector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID)
        ),
            uid.caseInsensitiveCompare(ParvitarConstants.deviceUUID.uuidString) == .orderedSame {
            return true
        }

        if let name = copyDeviceStringProperty(
            device: deviceID,
            selector: CMIOObjectPropertySelector(kCMIOObjectPropertyName)
        ),
            name.localizedCaseInsensitiveContains(ParvitarConstants.cameraDeviceName) {
            return true
        }

        return false
    }

    private func findParvitarUIDViaAVFoundation() -> String? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .builtInWideAngleCamera],
            mediaType: .video,
            position: .unspecified
        )

        if let directMatch = discovery.devices.first(
            where: { $0.uniqueID.caseInsensitiveCompare(ParvitarConstants.deviceUUID.uuidString) == .orderedSame }
        ) {
            return directMatch.uniqueID
        }

        return discovery.devices.first(
            where: { $0.localizedName.localizedCaseInsensitiveContains(ParvitarConstants.cameraDeviceName) }
        )?.uniqueID
    }

    private func copyDeviceStringProperty(
        device: CMIODeviceID,
        selector: CMIOObjectPropertySelector
    ) -> String? {
        var property = makeGlobalPropertyAddress(selector: selector)

        var dataSize: UInt32 = 0
        let sizeStatus = CMIOObjectGetPropertyDataSize(
            device,
            &property,
            0,
            nil,
            &dataSize
        )
        guard sizeStatus == noErr else {
            return nil
        }
        guard dataSize > 0 else {
            return nil
        }

        var dataUsed: UInt32 = 0
        var value: Unmanaged<CFString>?
        let getStatus = CMIOObjectGetPropertyData(
            device,
            &property,
            0,
            nil,
            UInt32(MemoryLayout<Unmanaged<CFString>?>.size),
            &dataUsed,
            &value
        )
        guard getStatus == noErr else {
            return nil
        }
        guard let value else {
            return nil
        }
        return value.takeUnretainedValue() as String
    }

    private func findSinkStream(on device: CMIODeviceID) -> CMIOStreamID? {
        var property = makeGlobalPropertyAddress(
            selector: CMIOObjectPropertySelector(kCMIODevicePropertyStreams)
        )

        var dataSize: UInt32 = 0
        var dataUsed: UInt32 = 0
        let sizeStatus = CMIOObjectGetPropertyDataSize(device, &property, 0, nil, &dataSize)
        guard sizeStatus == noErr else {
            logger.error("Failed to query stream list size: \(sizeStatus)")
            return nil
        }
        guard dataSize > 0 else {
            return nil
        }

        let streamCount = Int(dataSize) / MemoryLayout<CMIOStreamID>.size
        var streams = [CMIOStreamID](repeating: 0, count: streamCount)
        let listStatus = CMIOObjectGetPropertyData(
            device,
            &property,
            0,
            nil,
            dataSize,
            &dataUsed,
            &streams
        )
        guard listStatus == noErr else {
            logger.error("Failed to read stream list: \(listStatus)")
            return nil
        }

        // Prefer explicit stream name match, then direction fallback.
        for stream in streams {
            let streamName = copyStreamName(stream: stream) ?? "<unnamed>"

            var dirProperty = makeGlobalPropertyAddress(
                selector: CMIOObjectPropertySelector(kCMIOStreamPropertyDirection)
            )

            var direction: UInt32 = 0
            let dirSize = UInt32(MemoryLayout<UInt32>.size)
            var dirUsed: UInt32 = 0
            let directionStatus = CMIOObjectGetPropertyData(
                stream,
                &dirProperty,
                0,
                nil,
                dirSize,
                &dirUsed,
                &direction
            )
            guard directionStatus == noErr else {
                logger.debug("Skipping stream \(stream) — failed to query direction (\(directionStatus))")
                continue
            }

            logger.debug(
                "Discovered stream id=\(stream), direction=\(direction), name=\(streamName, privacy: .public)"
            )

            if streamName.localizedCaseInsensitiveContains("sink") {
                logger.info("Selected sink stream by name: \(streamName, privacy: .public) [id: \(stream)]")
                return stream
            }

            // kCMIOStreamPropertyDirection: 0 = output stream, 1 = input stream.
            // For this app-side producer, we must bind to the extension's sink stream,
            // which presents as direction 0 in the client process.
            if direction == 0 {
                logger.info("Selected sink stream by direction=0: \(streamName, privacy: .public) [id: \(stream)]")
                return stream
            }
        }

        return nil
    }

    private func copyStreamName(stream: CMIOStreamID) -> String? {
        var property = makeGlobalPropertyAddress(
            selector: CMIOObjectPropertySelector(kCMIOObjectPropertyName)
        )

        var dataSize: UInt32 = 0
        let sizeStatus = CMIOObjectGetPropertyDataSize(
            stream,
            &property,
            0,
            nil,
            &dataSize
        )
        guard sizeStatus == noErr else {
            return nil
        }

        var dataUsed: UInt32 = 0
        var name: CFString = "" as CFString
        let getStatus = CMIOObjectGetPropertyData(
            stream,
            &property,
            0,
            nil,
            dataSize,
            &dataUsed,
            &name
        )
        guard getStatus == noErr else {
            return nil
        }
        return name as String
    }
}
