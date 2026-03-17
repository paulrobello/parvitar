// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreMediaIO
import Foundation
import os

/// The virtual camera device that exposes source and sink streams.
final class ExtensionDevice: NSObject, CMIOExtensionDeviceSource {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ExtensionDevice"
    )

    let sourceStream: ExtensionSourceStream
    let sinkStream: ExtensionSinkStream
    private var observers: [NSObjectProtocol] = []
    lazy var device: CMIOExtensionDevice = .init(
        localizedName: ParvitarConstants.cameraDeviceName,
        deviceID: ParvitarConstants.deviceUUID,
        legacyDeviceID: nil,
        source: self
    )

    override init() {
        sourceStream = ExtensionSourceStream()
        sinkStream = ExtensionSinkStream()
        super.init()

        // Wire sink → source: frames received on sink are forwarded to source
        sinkStream.onFrameReceived = { [weak self] (sampleBuffer: CMSampleBuffer) in
            self?.sourceStream.enqueue(sampleBuffer)
        }

        setupObservers()

        // Add streams to device
        do {
            try device.addStream(sourceStream.stream)
            try device.addStream(sinkStream.stream)
        } catch {
            logger.error("Failed to add streams: \(error.localizedDescription)")
        }

        logger.info("ExtensionDevice initialized: \(ParvitarConstants.cameraDeviceName)")
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    private func setupObservers() {
        observers.append(
            ParvitarNotification.observe(ParvitarNotification.startStreaming) { [weak self] in
                self?.sinkStream.setProducerStreaming(true)
                self?.sourceStream.setProducerStreaming(true)
            }
        )
        observers.append(
            ParvitarNotification.observe(ParvitarNotification.stopStreaming) { [weak self] in
                self?.sinkStream.setProducerStreaming(false)
                self?.sourceStream.setProducerStreaming(false)
            }
        )
    }

    // MARK: - CMIOExtensionDeviceSource

    var availableProperties: Set<CMIOExtensionProperty> {
        [.deviceTransportType, .deviceModel]
    }

    func deviceProperties(
        forProperties properties: Set<CMIOExtensionProperty>
    ) throws -> CMIOExtensionDeviceProperties {
        let deviceProperties = CMIOExtensionDeviceProperties(dictionary: [:])
        if properties.contains(.deviceTransportType) {
            // kIOAudioDeviceTransportTypeVirtual = 'virt' = 0x76697274
            deviceProperties.transportType = 0x7669_7274
        }
        if properties.contains(.deviceModel) {
            deviceProperties.model = ParvitarConstants.cameraModel
        }
        return deviceProperties
    }

    func setDeviceProperties(
        _: CMIOExtensionDeviceProperties
    ) throws {
        // Read-only device
    }
}
