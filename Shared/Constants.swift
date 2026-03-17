// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Shared constants used by both the main app and the camera extension.
enum ParvitarConstants {
    /// Bundle identifier for the main application.
    static let appBundleID = "dev.probello.Parvitar"

    /// Bundle identifier for the camera extension.
    static let extensionBundleID = "dev.probello.Parvitar.Extension"

    /// App group identifier for shared data between app and extension.
    static let appGroupID = "QMLVG482FY.dev.probello.Parvitar.Extension"

    /// The name displayed for the virtual camera device.
    static let cameraDeviceName = "Parvitar Camera"

    /// The manufacturer name for the virtual camera.
    static let cameraManufacturer = "Parvitar"

    /// Model name for the virtual camera device.
    static let cameraModel = "Parvitar Virtual Camera"

    /// Default capture resolution width.
    static let defaultWidth: Int32 = 1280

    /// Default capture resolution height.
    static let defaultHeight: Int32 = 720

    /// Default frames per second.
    static let defaultFPS: Int32 = 30

    /// Pixel format used throughout the pipeline (BGRA).
    static let pixelFormat: UInt32 = 0x4247_5241 // kCVPixelFormatType_32BGRA

    /// UUID for the virtual camera device (stable across launches).
    static let deviceUUID = UUID(uuidString: "E3B0C442-98FC-1C14-B39F-4C4E0A1B2D3E")!

    /// UUID for the source stream (video output to apps).
    static let sourceStreamUUID = UUID(uuidString: "A1B2C3D4-E5F6-7890-ABCD-EF1234567890")!

    /// UUID for the sink stream (video input from main app).
    static let sinkStreamUUID = UUID(uuidString: "F0E1D2C3-B4A5-9687-7856-341201EFCDAB")!

    /// os.Logger subsystem for unified logging.
    static let logSubsystem = "dev.probello.parvitar"
}
