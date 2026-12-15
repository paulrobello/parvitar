// SPDX-License-Identifier: MIT

import CoreVideo
@testable import Parvitar
import XCTest

@MainActor
final class PipelinePreviewTests: XCTestCase {
    func testFallbackDoesNotCoverLoadStatus() throws {
        let state = try AppState(defaults: XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
        state.useRealCameraPassthrough = false
        let pipeline = PipelineManager()
        pipeline.isRunning = true
        pipeline.isModelLoading = true
        var images = 0
        for index in 0 ..< 300 {
            if index == 30 {
                pipeline.isModelLoading = false
                pipeline.modelLoadError = "The avatar file could not be read."
            }
            autoreleasepool {
                pipeline.renderFrame(appState: state)
                if pipeline.previewImage != nil { images += 1 }
            }
        }
        XCTAssertEqual(pipeline.fallbackFrameNumber, 300)
        XCTAssertEqual(images, 0)
        pipeline.modelLoadError = nil
        pipeline.renderFrame(appState: state)
        XCTAssertEqual(pipeline.previewImage?.size, CGSize(width: 1280, height: 720))
    }

    func testPatternWrapsAndRespectsRowStride() throws {
        let buffer = try XCTUnwrap(PixelBufferHelpers.createPixelBuffer(width: 3, height: 2))
        PixelBufferHelpers.generateTestPattern(pixelBuffer: buffer, frameNumber: .max)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        for row in 0 ..< 2 {
            let start = base.advanced(by: row * CVPixelBufferGetBytesPerRow(buffer))
            XCTAssertEqual(Array(UnsafeRawBufferPointer(start: start, count: 12)),
                           [255, 255, 255, 255, 0, 255, 255, 255, 255, 255, 0, 255])
        }
    }

    func testSupersededLoadCannotOverwriteLatestStatus() async throws {
        let pipeline = PipelineManager()
        let renderer = DelayedRenderer()
        pipeline.renderer = renderer
        let url = URL(fileURLWithPath: "/avatar")
        renderer.onFirstLoad = { try await pipeline.loadAvatarModel(from: url) }
        try await pipeline.loadAvatarModel(from: url)
        XCTAssertFalse(pipeline.isModelLoading)
        XCTAssertNil(pipeline.modelLoadError)
    }
}

@MainActor
private final class DelayedRenderer: AvatarRenderer {
    let name = "Delayed"
    let outputSize = (width: 1280.0, height: 720.0)
    let isReady = false
    var onFirstLoad: (() async throws -> Void)?

    func loadModel(from _: URL) async throws {
        guard let onFirstLoad else { return }
        self.onFirstLoad = nil
        try await onFirstLoad()
        throw CancellationError()
    }

    func updateBlendshapes(_: BlendshapeData) {}
    func renderFrame() -> CVPixelBuffer? { nil }
    func cleanup() {}
}
