// SPDX-License-Identifier: MIT

import CoreVideo
@testable import Parvitar
import XCTest

@MainActor
final class PixelAvatarRendererTests: XCTestCase {
    private func makeRenderer() async throws -> PixelAvatarRenderer {
        let renderer = PixelAvatarRenderer()
        renderer.cameraZoom = 1.2
        renderer.mirrorMode = false
        renderer.backgroundMode = .transparent
        try await renderer.loadModel(from: PipelineManager.findDefaultSpriteDirectory())
        return renderer
    }

    private func pixels(_ renderer: PixelAvatarRenderer, _ x: Range<Int>, _ y: Range<Int>) throws -> Data {
        let buffer = try XCTUnwrap(renderer.renderFrame())
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_32BGRA)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var result = Data()
        for row in y {
            let address = base.advanced(by: row * stride + 4 * x.lowerBound)
            result.append(address.assumingMemoryBound(to: UInt8.self), count: 4 * x.count)
        }
        return result
    }

    func testPortraitCutoutAndCombinedFeatures() async throws {
        let renderer = try await makeRenderer()
        XCTAssertEqual(try pixels(renderer, 420 ..< 421, 120 ..< 121), Data([0, 0, 0, 0]))
        XCTAssertEqual(try pixels(renderer, 640 ..< 641, 300 ..< 301).last, 255)
        renderer.backgroundMode = .greenScreen
        XCTAssertEqual(try Array(pixels(renderer, 420 ..< 421, 120 ..< 121)), [0, 255, 0, 255])
        let idleEyes = try pixels(renderer, 500 ..< 780, 280 ..< 370)
        let idleMouth = try pixels(renderer, 580 ..< 700, 395 ..< 445)
        // At maximum tilt the chin can cover the collar.
        let body = try pixels(renderer, 490 ..< 790, 505 ..< 640)
        renderer.manualOverride = true
        renderer.manualEyes = .closed
        renderer.manualMouth = .open
        XCTAssertNotEqual(try pixels(renderer, 500 ..< 780, 280 ..< 370), idleEyes)
        XCTAssertNotEqual(try pixels(renderer, 580 ..< 700, 395 ..< 445), idleMouth)
        renderer.manualHeadTilt = .left
        renderer.manualExpression = .angry
        let combined = try pixels(renderer, 375 ..< 905, 0 ..< 460)
        renderer.manualMouth = .neutral
        XCTAssertNotEqual(try pixels(renderer, 375 ..< 905, 0 ..< 460), combined)
        let after = try pixels(renderer, 490 ..< 790, 505 ..< 640)
        XCTAssertEqual(after, body)
    }

    func testWinkSpeechAndHandMotionStayIndependent() async throws {
        let renderer = try await makeRenderer()
        let left = try pixels(renderer, 665 ..< 765, 280 ..< 370)
        let right = try pixels(renderer, 510 ..< 620, 280 ..< 370)
        let mouth = try pixels(renderer, 570 ..< 710, 395 ..< 446)
        var data = BlendshapeData.empty
        data[.eyeBlinkLeft] = 0.9
        data[.jawOpen] = 0.9
        renderer.updateBlendshapes(data)
        XCTAssertNotEqual(try pixels(renderer, 665 ..< 765, 280 ..< 370), left)
        XCTAssertEqual(try pixels(renderer, 510 ..< 620, 280 ..< 370), right)
        XCTAssertNotEqual(try pixels(renderer, 570 ..< 710, 395 ..< 446), mouth)
        let talking = try pixels(renderer, 570 ..< 710, 395 ..< 446)
        data.leftHand.isDetected = true
        data.leftHand[.wrist] = SIMD2(0.7, 0.5)
        var poses = Set<Data>()
        for gesture in HandGesture.allCases {
            data.gestures = [gesture]
            renderer.updateBlendshapes(data)
            try poses.insert(pixels(renderer, 821 ..< 980, 285 ..< 477))
            XCTAssertEqual(try pixels(renderer, 570 ..< 710, 395 ..< 446), talking)
        }
        XCTAssertEqual(poses.count, HandGesture.allCases.count)
    }

    func testMouthHeightAndMirrorAreLocalToTheirControls() async throws {
        let renderer = try await makeRenderer()
        let eyes = try pixels(renderer, 500 ..< 780, 280 ..< 370)
        let mouth = try pixels(renderer, 580 ..< 700, 395 ..< 445)
        renderer.mouthHeightOffset = 0.5
        XCTAssertEqual(try pixels(renderer, 500 ..< 780, 280 ..< 370), eyes)
        XCTAssertNotEqual(try pixels(renderer, 580 ..< 700, 395 ..< 445), mouth)

        var data = BlendshapeData.empty
        data.isFaceDetected = true
        data.headTranslation.x = 0.3
        renderer.updateBlendshapes(data)
        XCTAssertEqual(try pixels(renderer, 850 ..< 851, 300 ..< 301).last, 255)
        renderer.mirrorMode = true
        XCTAssertEqual(try pixels(renderer, 850 ..< 851, 300 ..< 301).last, 0)
        XCTAssertEqual(try pixels(renderer, 430 ..< 431, 300 ..< 301).last, 255)
    }

    func testTwoHandsCanShowDifferentGestures() async throws {
        let renderer = try await makeRenderer()
        var frame = BlendshapeData.empty
        frame.isFaceDetected = true
        frame.leftHand.isDetected = true
        frame.leftHand[.wrist] = SIMD2(0.7, 0.5)
        frame.leftHand.gestures = [.heart]
        frame.rightHand.isDetected = true
        frame.rightHand[.wrist] = SIMD2(0.3, 0.5)
        frame.rightHand.gestures = [.point]
        frame.gestures = [.heart, .point]
        renderer.updateBlendshapes(frame)
        let left = try pixels(renderer, 821 ..< 980, 285 ..< 477)
        let right = try pixels(renderer, 300 ..< 459, 285 ..< 477)
        frame.rightHand.gestures = [.peace]
        frame.gestures = [.heart, .peace]
        renderer.updateBlendshapes(frame)
        XCTAssertEqual(try pixels(renderer, 821 ..< 980, 285 ..< 477), left)
        XCTAssertNotEqual(try pixels(renderer, 300 ..< 459, 285 ..< 477), right)
    }

    func testCameraFacingPalmsHaveInwardThumbsOnBothSides() async throws {
        let renderer = try await makeRenderer()
        var frame = BlendshapeData.empty
        frame.faceBounds = SIMD4(0.38, 0.3, 0.24, 0.4)
        frame.isFaceDetected = true
        frame.gestures = [.openPalm]
        frame.leftHand.isDetected = true
        frame.leftHand.gestures = [.openPalm]
        frame.leftHand[.wrist] = SIMD2(0.735, 0.275)
        frame.rightHand.isDetected = true
        frame.rightHand.gestures = [.openPalm]
        frame.rightHand[.wrist] = SIMD2(0.265, 0.275)
        renderer.updateBlendshapes(frame)

        for mirrored in [false, true] {
            renderer.mirrorMode = mirrored
            let output = try pixels(renderer, 0 ..< 1280, 0 ..< 720)
            for side in [-1, 1] {
                // At the thumb row, the palm extends inward and the outer edge has already tapered.
                let wristX = 640 + side * 258
                XCTAssertEqual(output[(489 * 1280 + wristX - side * 51) * 4 + 3], 255)
                XCTAssertEqual(output[(489 * 1280 + wristX + side * 51) * 4 + 3], 0)
            }
        }
    }

    func testDistantWristsCannotStretchTheSleevesAcrossTheFrame() async throws {
        let renderer = try await makeRenderer()
        var frame = BlendshapeData.empty
        frame.isFaceDetected = true
        frame.faceBounds = SIMD4(0.45, 0.425, 0.1, 0.15)
        frame.leftHand.isDetected = true
        frame.rightHand.isDetected = true
        frame.leftHand.gestures = [.openPalm]
        frame.rightHand.gestures = [.openPalm]
        frame.gestures = [.openPalm]
        for y: Float in [0.05, 0.47, 0.95] {
            frame.leftHand[.wrist] = SIMD2(0.98, y)
            frame.rightHand[.wrist] = SIMD2(0.02, y)
            renderer.updateBlendshapes(frame)
            for columns in [280 ..< 415, 865 ..< 1000] {
                let hands = try pixels(renderer, columns, 0 ..< 720)
                XCTAssertTrue(hands.contains(where: { $0 != 0 }), "The wrist should remain visible")
            }
            for columns in [0 ..< 280, 1000 ..< 1280] {
                let margin = try pixels(renderer, columns, 0 ..< 720)
                XCTAssertFalse(margin.contains(where: { $0 != 0 }), "Arm escaped the portrait at wrist height \(y)")
            }
        }
    }

    func testShortRaisedArmsKeepOneElbowAndGestureIdentity() async throws {
        let renderer = try await makeRenderer()
        var frame = BlendshapeData.empty
        frame.isFaceDetected = true
        frame.faceBounds = SIMD4(0.38, 0.3, 0.24, 0.4)
        frame.leftHand.isDetected = true
        frame.leftHand[.wrist] = SIMD2(0.735, 0.47)
        frame.rightHand.isDetected = true
        frame.rightHand[.wrist] = SIMD2(0.265, 0.47)

        for mirrored in [false, true] {
            renderer.mirrorMode = mirrored
            frame.leftHand.gestures = [.heart]
            frame.rightHand.gestures = [.openPalm]
            frame.gestures = [.heart, .openPalm]
            renderer.updateBlendshapes(frame)
            let output = try pixels(renderer, 0 ..< 1280, 0 ..< 720)
            func opaque(_ x: Int, _ y: Int) -> Bool {
                let column = mirrored ? 1279 - x : x
                return output[(y * 1280 + column) * 4 + 3] != 0
            }

            // Distinct gestures must follow their own wrists through the final mirror transform.
            XCTAssertTrue(opaque(919, 369))
            XCTAssertFalse(opaque(877, 369))
            XCTAssertTrue(opaque(433, 393))
            XCTAssertFalse(opaque(331, 393))

            for sign in [-1, 1] {
                XCTAssertTrue(opaque(640 + sign * 222, 534), "Elbow must join the two links")
                XCTAssertTrue(opaque(640 + sign * 174, 522), "Upper arm must reach the elbow")
                XCTAssertTrue(opaque(640 + sign * 246, 486), "Forearm must reach the wrist")
                XCTAssertFalse(opaque(640 + sign * 174, 464), "Keep the space inside the bend clear")
            }
        }
    }

    func testManualOverrideIgnoresCameraPositionAndHands() async throws {
        let renderer = try await makeRenderer()
        renderer.manualOverride = true
        let baseline = try pixels(renderer, 0 ..< 1280, 0 ..< 720)
        var data = BlendshapeData.empty
        data.isFaceDetected = true
        data.headTranslation = SIMD3(0.2, 0.4, -0.1)
        data.headRotation.z = 0.25
        data.leftHand.isDetected = true
        data.leftHand[.wrist] = SIMD2(0.7, 0.4)
        data.gestures = [.heart]
        renderer.updateBlendshapes(data)
        XCTAssertEqual(try pixels(renderer, 0 ..< 1280, 0 ..< 720), baseline)
        renderer.manualOverride = false
        XCTAssertNotEqual(try pixels(renderer, 0 ..< 1280, 0 ..< 720), baseline)
    }

    func testCustomFolderUsesVariantsAndRestoresBundledPortrait() async throws {
        let renderer = try await makeRenderer()
        let bundled = PipelineManager.findDefaultSpriteDirectory()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let baseline = try pixels(renderer, 360 ..< 920, 70 ..< 600)
        for (source, name) in [("pixel_portrait.png", "base.png"), ("pixel_hands.png", "eyes_closed.png")] {
            try FileManager.default.copyItem(at: bundled.appendingPathComponent(source), to: directory.appendingPathComponent(name))
        }
        try await renderer.loadModel(from: directory)
        renderer.manualOverride = true
        let custom = try pixels(renderer, 360 ..< 920, 70 ..< 600)
        XCTAssertNotEqual(custom, baseline)
        renderer.manualEyes = .closed
        XCTAssertNotEqual(try pixels(renderer, 360 ..< 920, 70 ..< 600), custom)
        renderer.manualEyes = .neutral
        try await renderer.loadModel(from: bundled)
        XCTAssertEqual(try pixels(renderer, 360 ..< 920, 70 ..< 600), baseline)
    }
}
