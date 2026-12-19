// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreImage
import CoreVideo
import Metal
@testable import Parvitar
import RealityKit
import VRMRealityKit
import XCTest

@MainActor
final class VRMAvatarRendererTests: XCTestCase {
    func testTrackedArmFollowsWristAcrossCenterAndRelaxes() async throws {
        let url = try XCTUnwrap(Bundle(for: VRMAvatarRenderer.self).url(forResource: "default_avatar", withExtension: "vrm"))
        let renderer = VRMAvatarRenderer()
        defer { renderer.cleanup() }
        try await renderer.loadModel(from: url)
        let rig = try XCTUnwrap(renderer.vrmNode)
        let left = try XCTUnwrap(rig.entity(for: .leftHand))
        let right = try XCTUnwrap(rig.entity(for: .rightHand))
        let shoulder = try XCTUnwrap(rig.entity(for: .leftUpperArm)).position(relativeTo: nil)
        let elbow = try XCTUnwrap(rig.entity(for: .leftLowerArm))
        let restLeft = left.position(relativeTo: nil)
        let restRight = right.position(relativeTo: nil)
        XCTAssertGreaterThan(shoulder.x, 0)
        XCTAssertLessThan(restLeft.y, shoulder.y)
        XCTAssertGreaterThan(restLeft.z, shoulder.z)

        func settle(_ data: BlendshapeData) {
            renderer.updateBlendshapes(data)
            for _ in 0 ..< 60 { renderer.updatePose() }
        }

        var data = BlendshapeData.empty
        data.leftHand.isDetected = true
        data.leftHand.setConfidence(1, for: .wrist)
        data.leftHand[.wrist] = SIMD2(0.72, 0.65)
        data.leftHand[.indexMCP] = SIMD2(0.69, 0.77)
        data.leftHand[.littleMCP] = SIMD2(0.75, 0.77)
        renderer.mirrorMode = false
        settle(data)
        let raised = left.position(relativeTo: nil)
        XCTAssertGreaterThan(raised.x, shoulder.x)
        XCTAssertGreaterThan(raised.y, shoulder.y)
        XCTAssertGreaterThan(raised.z, shoulder.z)
        XCTAssertLessThan(elbow.position(relativeTo: nil).y, shoulder.y)
        let index = try XCTUnwrap(rig.entity(for: .leftIndexProximal)).position(relativeTo: nil)
        let little = try XCTUnwrap(rig.entity(for: .leftLittleProximal)).position(relativeTo: nil)
        XCTAssertGreaterThan(index.y, raised.y)
        XCTAssertLessThan(index.x, little.x)
        XCTAssertLessThan(simd_distance(right.position(relativeTo: nil), restRight), 0.001)

        renderer.mirrorMode = true
        settle(data)
        let reflected = right.position(relativeTo: nil)
        XCTAssertEqual(reflected.x, -raised.x, accuracy: 0.005)
        XCTAssertEqual(reflected.y, raised.y, accuracy: 0.005)
        XCTAssertEqual(reflected.z, raised.z, accuracy: 0.005)
        let reflectedIndex = try XCTUnwrap(rig.entity(for: .rightIndexProximal)).position(relativeTo: nil)
        XCTAssertEqual(reflectedIndex.x, -index.x, accuracy: 0.005)
        XCTAssertEqual(reflectedIndex.y, index.y, accuracy: 0.005)
        XCTAssertLessThan(simd_distance(left.position(relativeTo: nil), restLeft), 0.001)

        data.leftHand.joints = [.wrist: SIMD2(0.42, 0.45)]
        settle(data)
        XCTAssertGreaterThan(right.position(relativeTo: nil).x, 0)
        XCTAssertGreaterThan(right.position(relativeTo: nil).z, shoulder.z)
        renderer.isHandIKEnabled = false
        settle(data)
        XCTAssertLessThan(simd_distance(right.position(relativeTo: nil), restRight), 0.001)
        renderer.isHandIKEnabled = true
        data.rightHand = data.leftHand
        data.rightHand[.wrist] = SIMD2(0.25, 0.55)
        settle(data)
        XCTAssertGreaterThan(left.position(relativeTo: nil).x, right.position(relativeTo: nil).x)
        XCTAssertGreaterThan(left.position(relativeTo: nil).y, right.position(relativeTo: nil).y)
        data.leftHand.setConfidence(0.1, for: .wrist)
        data.rightHand = HandData()
        settle(data)
        XCTAssertLessThan(simd_distance(left.position(relativeTo: nil), restLeft), 0.001)
        XCTAssertLessThan(simd_distance(right.position(relativeTo: nil), restRight), 0.001)
    }

    func testHeadGazeAndWinkFollowMirrorAndReset() async throws {
        let url = try XCTUnwrap(Bundle(for: VRMAvatarRenderer.self).url(forResource: "default_avatar", withExtension: "vrm"))
        let renderer = VRMAvatarRenderer()
        defer { renderer.cleanup() }
        try await renderer.loadModel(from: url)
        let rig = try XCTUnwrap(renderer.vrmNode)
        let head = try XCTUnwrap(rig.entity(for: .head))
        let neck = try XCTUnwrap(rig.entity(for: .neck))
        let eye = try XCTUnwrap(rig.entity(for: .leftEye))
        let headRest = head.orientation(relativeTo: nil)
        let neckRest = neck.orientation(relativeTo: nil)
        let eyeRest = eye.orientation
        let origin = rig.position
        renderer.headSensitivity = 1
        var data = BlendshapeData.empty
        data.isFaceDetected = true
        data.headRotation = SIMD3(0.1, 0.2, 0.3)
        data.headTranslation = SIMD3(0.1, 0.1, -0.1)
        data[.eyeLookInLeft] = 1
        data[.eyeLookOutRight] = 1
        data[.eyeBlinkRight] = 1
        for mirrored in [false, true] {
            let sign: Float = mirrored ? -1 : 1
            renderer.mirrorMode = mirrored
            renderer.updateBlendshapes(data)
            renderer.updatePose()
            let turn = head.orientation(relativeTo: nil) * headRest.inverse
            let neckTurn = neck.orientation(relativeTo: nil) * neckRest.inverse
            XCTAssertGreaterThan(turn.imag.x, 0)
            XCTAssertGreaterThan(turn.imag.y * sign, 0)
            XCTAssertGreaterThan(turn.imag.z * sign, 0)
            XCTAssertEqual(neckTurn.angle, turn.angle * 0.3, accuracy: 0.001)
            XCTAssertGreaterThan((rig.position.x - origin.x) * sign, 0)
            XCTAssertGreaterThan(rig.position.y, origin.y)
            XCTAssertGreaterThan(rig.position.z, origin.z)
            XCTAssertGreaterThan((eye.orientation * eyeRest.inverse).imag.y * sign, 0)
            XCTAssertEqual(rig.instance?.expression(for: .preset(.blinkRight)), mirrored ? 0 : 1)
            XCTAssertEqual(rig.instance?.expression(for: .preset(.blinkLeft)), mirrored ? 1 : 0)
        }
        renderer.updateBlendshapes(.empty)
        renderer.updatePose()
        XCTAssertEqual(rig.position, origin)
        XCTAssertEqual(abs(simd_dot(head.orientation(relativeTo: nil), headRest)), 1, accuracy: 0.0001)
        XCTAssertEqual(abs(simd_dot(eye.orientation, eyeRest)), 1, accuracy: 0.0001)
    }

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
