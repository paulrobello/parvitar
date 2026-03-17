// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Virtual camera fallback source when sink frames are unavailable.
enum VirtualCameraFallbackMode: String, CaseIterable, Identifiable {
    case bars
    case image

    var id: Self {
        self
    }

    var displayName: String {
        switch self {
        case .bars:
            "Bars"
        case .image:
            "Image"
        }
    }
}

/// Shared settings for extension-side fallback behavior, stored in app-group defaults.
enum VirtualCameraFallbackSettings {
    enum FallbackError: LocalizedError {
        case appGroupUnavailable
        case imageCopyFailed(source: URL, destination: URL)

        var errorDescription: String? {
            switch self {
            case .appGroupUnavailable:
                "App Group storage is unavailable. Verify app-group entitlements."
            case let .imageCopyFailed(source, destination):
                "Failed to copy fallback image from \(source.path) to \(destination.path)"
            }
        }
    }

    private enum Keys {
        static let mode = "parvitar.virtualCameraFallbackMode"
        static let imageRelativePath = "parvitar.virtualCameraFallbackImageRelativePath"
    }

    private static let fallbackDirectoryName = "VirtualCameraFallback"
    private static let fallbackFilePrefix = "no-feed-fallback"

    static func loadMode() -> VirtualCameraFallbackMode {
        guard
            let defaults = sharedDefaults,
            let rawValue = defaults.string(forKey: Keys.mode),
            let mode = VirtualCameraFallbackMode(rawValue: rawValue)
        else {
            return .bars
        }
        return mode
    }

    static func saveMode(_ mode: VirtualCameraFallbackMode) {
        sharedDefaults?.set(mode.rawValue, forKey: Keys.mode)
    }

    static func loadImageURL() -> URL? {
        guard
            let defaults = sharedDefaults,
            let relativePath = defaults.string(forKey: Keys.imageRelativePath),
            let baseURL = appGroupContainerURL
        else {
            return nil
        }

        let imageURL = baseURL.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: imageURL.path) ? imageURL : nil
    }

    static func saveImage(from sourceURL: URL) throws -> URL {
        guard let baseURL = appGroupContainerURL else {
            throw FallbackError.appGroupUnavailable
        }
        guard let defaults = sharedDefaults else {
            throw FallbackError.appGroupUnavailable
        }

        let fallbackDirectory = baseURL.appendingPathComponent(fallbackDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: fallbackDirectory, withIntermediateDirectories: true)

        // Remove any previous fallback image variants.
        if let entries = try? FileManager.default.contentsOfDirectory(
            at: fallbackDirectory,
            includingPropertiesForKeys: nil
        ) {
            for entry in entries where entry.lastPathComponent.hasPrefix(fallbackFilePrefix) {
                try? FileManager.default.removeItem(at: entry)
            }
        }

        let ext = sourceURL.pathExtension.isEmpty ? "png" : sourceURL.pathExtension
        let destinationURL = fallbackDirectory.appendingPathComponent("\(fallbackFilePrefix).\(ext)")

        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        } catch {
            throw FallbackError.imageCopyFailed(source: sourceURL, destination: destinationURL)
        }

        let relativePath = "\(fallbackDirectoryName)/\(destinationURL.lastPathComponent)"
        defaults.set(relativePath, forKey: Keys.imageRelativePath)
        return destinationURL
    }

    static func clearImage() {
        sharedDefaults?.removeObject(forKey: Keys.imageRelativePath)

        guard let baseURL = appGroupContainerURL else { return }
        let fallbackDirectory = baseURL.appendingPathComponent(fallbackDirectoryName, isDirectory: true)
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: fallbackDirectory,
                includingPropertiesForKeys: nil
            )
        else {
            return
        }

        for entry in entries where entry.lastPathComponent.hasPrefix(fallbackFilePrefix) {
            try? FileManager.default.removeItem(at: entry)
        }
    }

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: ParvitarConstants.appGroupID)
    }

    private static var appGroupContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ParvitarConstants.appGroupID)
    }
}
