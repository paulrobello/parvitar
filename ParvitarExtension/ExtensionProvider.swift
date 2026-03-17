// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreMediaIO
import Foundation
import os

/// The CMIOExtension provider that registers the virtual camera device.
final class ExtensionProvider: NSObject, CMIOExtensionProviderSource {
    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "ExtensionProvider"
    )

    private(set) var provider: CMIOExtensionProvider!
    let device: ExtensionDevice
    private var connectedClientCount = 0

    override init() {
        device = ExtensionDevice()
        super.init()
        provider = CMIOExtensionProvider(
            source: self,
            clientQueue: nil
        )

        // Add device to provider
        do {
            try provider.addDevice(device.device)
        } catch {
            logger.error("Failed to add device to provider: \(error.localizedDescription)")
        }

        logger.info("ExtensionProvider initialized")

        // Notify the main app
        ParvitarNotification.post(ParvitarNotification.extensionReady)
    }

    // MARK: - CMIOExtensionProviderSource

    func connect(to client: CMIOExtensionClient) throws {
        connectedClientCount += 1
        let signingID = client.signingID ?? "unknown"
        logger.info("Client connected: \(signingID, privacy: .public), count=\(self.connectedClientCount)")
    }

    func disconnect(from client: CMIOExtensionClient) {
        connectedClientCount = max(connectedClientCount - 1, 0)
        let signingID = client.signingID ?? "unknown"
        logger.info("Client disconnected: \(signingID, privacy: .public), count=\(self.connectedClientCount)")
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        [.providerManufacturer]
    }

    func providerProperties(
        forProperties properties: Set<CMIOExtensionProperty>
    ) throws -> CMIOExtensionProviderProperties {
        let providerProperties = CMIOExtensionProviderProperties(dictionary: [:])
        if properties.contains(.providerManufacturer) {
            providerProperties.manufacturer = ParvitarConstants.cameraManufacturer
        }
        return providerProperties
    }

    func setProviderProperties(
        _: CMIOExtensionProviderProperties
    ) throws {
        // Read-only provider
    }
}
