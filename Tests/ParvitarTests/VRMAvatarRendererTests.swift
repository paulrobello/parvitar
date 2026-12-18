// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreImage
import CoreVideo
import Metal
@testable import Parvitar
import RealityKit
import XCTest

@MainActor
final class VRMAvatarRendererTests: XCTestCase {
    func testAudioAndAutomaticBlinkAnimateWithoutFaceLock() {
        let renderer = VRMAvatarRenderer()
        var data = BlendshapeData.empty
        XCTAssertEqual(renderer.expressionWeights(from: data)[.preset(.neutral)], 1)
        data[.jawOpen] = 0.75
        data[.eyeBlinkLeft] = 0.5
        data[.eyeBlinkRight] = 0.5
        data.gestures = [.thumbsUp]
        let weights = renderer.expressionWeights(from: data)
        XCTAssertEqual(weights[.preset(.aa)], 0.75)
        XCTAssertEqual(weights[.preset(.blink)], 0.5)
        XCTAssertEqual(weights[.preset(.happy)], 0.95)
        XCTAssertEqual(weights[.preset(.neutral)], 0)
    }

    /// Excluded from CI via -skip-testing (ci.yml): hosted-CI VMs expose a
    /// paravirtualized GPU where RealityKit's ARView render path returns a nil
    /// frame, and env vars do not reach the test host to gate it in here. Runs
    /// in the local full gate on real GPUs.
    func testBundledAvatarProducesBGRAFrameOverGreenScreen() async throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "RealityKit rendering requires Metal")
        let url = try XCTUnwrap(Bundle(for: VRMAvatarRenderer.self).url(forResource: "default_avatar", withExtension: "vrm"))
        let renderer = VRMAvatarRenderer()
        renderer.backgroundMode = .greenScreen
        defer { renderer.cleanup() }

        try await renderer.loadModel(from: url)
        let frame = try XCTUnwrap(renderer.renderFrame())
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(frame), kCVPixelFormatType_32BGRA)
        XCTAssertEqual(CVPixelBufferGetWidth(frame), Int(ParvitarConstants.defaultWidth))
        XCTAssertEqual(CVPixelBufferGetHeight(frame), Int(ParvitarConstants.defaultHeight))
        let corners = [pixel(in: frame, x: 0, y: 0), pixel(in: frame, x: CVPixelBufferGetWidth(frame) - 1, y: 0)]
        XCTAssertTrue(corners.contains(where: isGreen), "Top corners BGRA: \(corners)")
        XCTAssertFalse(isGreen(pixel(in: frame, x: CVPixelBufferGetWidth(frame) / 2,
                                     y: CVPixelBufferGetHeight(frame) / 2)))

        renderer.backgroundMode = .transparent
        renderer.updateBackground()
        let transparentFrame = try XCTUnwrap(renderer.renderFrame())
        XCTAssertEqual(pixel(in: transparentFrame, x: 0, y: 0).w, 0)
    }

    func testImageBackgroundIsCopiedToBGRAOutput() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "RealityKit rendering requires Metal")
        let camera = Entity()
        camera.components.set(PerspectiveCameraComponent())
        let renderer = try OffscreenRenderer(width: 64, height: 64, content: Entity(), camera: camera)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
        let image = try XCTUnwrap(CIContext().createCGImage(red, from: CGRect(x: 0, y: 0, width: 2, height: 2)))
        renderer.setBackground(color: .black, image: image)
        let frame = try XCTUnwrap(renderer.render(deltaTime: 0))
        XCTAssertEqual(pixel(in: frame, x: 32, y: 32), SIMD4<UInt8>(0, 0, 255, 255))
    }

    private func pixel(in frame: CVPixelBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let address = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
        let offset = y * CVPixelBufferGetBytesPerRow(frame) + x * 4
        return SIMD4(address[offset], address[offset + 1], address[offset + 2], address[offset + 3])
    }

    private func isGreen(_ bgra: SIMD4<UInt8>) -> Bool {
        bgra.x < 16 && bgra.y > 240 && bgra.z < 16 && bgra.w == 255
    }
}
