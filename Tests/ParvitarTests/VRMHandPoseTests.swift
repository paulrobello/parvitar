// SPDX-License-Identifier: MIT

@testable import Parvitar
import RealityKit
import VRMRealityKit
import XCTest

@MainActor
final class VRMHandPoseTests: XCTestCase {
    func testElbowBendsRemainVisibleWithLowAndCloseHands() async throws {
        let renderer = VRMAvatarRenderer()
        let url = try XCTUnwrap(Bundle(for: VRMAvatarRenderer.self).url(forResource: "default_avatar", withExtension: "vrm"))
        renderer.cameraZoom = 1.2
        try await renderer.loadModel(from: url)
        defer { renderer.cleanup() }
        let rig = try XCTUnwrap(renderer.vrmNode)
        let camera = try XCTUnwrap(renderer.cameraNode)
        let lens = try XCTUnwrap(camera.components[PerspectiveCameraComponent.self])
        let tangent = tan(lens.fieldOfViewInDegrees * .pi / 360)
        let aspect = Float(renderer.outputSize.width / renderer.outputSize.height)

        func project(_ joint: Entity) -> SIMD2<Float> {
            let p = joint.position(relativeTo: camera)
            return SIMD2(p.x, p.y) / (-p.z * 2 * tangent)
        }
        for mirrored in [false, true] {
            renderer.mirrorMode = mirrored
            let shoulder = try XCTUnwrap(rig.entity(for: mirrored ? .rightUpperArm : .leftUpperArm))
            let elbow = try XCTUnwrap(rig.entity(for: mirrored ? .rightLowerArm : .leftLowerArm))
            let wrist = try XCTUnwrap(rig.entity(for: mirrored ? .rightHand : .leftHand))
            let upper = simd_distance(shoulder.position(relativeTo: nil), elbow.position(relativeTo: nil))
            let lower = simd_distance(elbow.position(relativeTo: nil), wrist.position(relativeTo: nil))
            for close in [false, true] {
                let target = close ? SIMD2<Float>(0.68, 0.43) : SIMD2<Float>(0.70, 0.22)
                var data = BlendshapeData.empty
                let input = hand(folded: [])
                data.leftHand = input
                for key in HandJoint.allCases {
                    data.leftHand[key] = target + (input[key] - input[.wrist]) * (close ? 3 : 1)
                }
                renderer.updateBlendshapes(data)
                for _ in 0 ..< 60 { renderer.updatePose() }
                let arm = elbow.position(relativeTo: nil) - shoulder.position(relativeTo: nil)
                let forearm = wrist.position(relativeTo: nil) - elbow.position(relativeTo: nil)
                XCTAssertEqual(simd_length(arm), upper, accuracy: 0.0001)
                XCTAssertEqual(simd_length(forearm), lower, accuracy: 0.0001)
                XCTAssertEqual(0.5 + project(wrist).x / aspect, mirrored ? 1 - target.x : target.x, accuracy: 0.002)
                XCTAssertEqual(0.5 + project(wrist).y, target.y, accuracy: 0.002)
                XCTAssertGreaterThan(arm.x * (mirrored ? -1 : 1), 0)
                XCTAssertLessThan(arm.y, 0)
                if close {
                    XCTAssertLessThan(simd_dot(simd_normalize(arm), simd_normalize(forearm)), cos(105 * Float.pi / 180))
                } else {
                    XCTAssertGreaterThan(arm.x * (mirrored ? -1 : 1), upper * 0.5)
                    let a = simd_normalize(project(elbow) - project(shoulder))
                    let b = simd_normalize(project(wrist) - project(elbow))
                    XCTAssertLessThan(simd_dot(a, b), cos(60 * Float.pi / 180))
                }
            }
        }
    }

    func testWristTiltAndPartialKnuckleTracking() throws {
        var input = hand(folded: [])
        let open = try XCTUnwrap(VRMHandPose(input, mirrored: false, aspect: 16 / 9))
        let up = SIMD3<Float>(0, 1, 0)
        XCTAssertEqual(open.orientation.act(up).y, 1, accuracy: 0.001)
        input[.indexMCP] = .zero
        input.setConfidence(0.1, for: .littleMCP)
        let partial = try XCTUnwrap(VRMHandPose(input, mirrored: false, aspect: 16 / 9))
        XCTAssertEqual(abs(simd_dot(open.orientation, partial.orientation)), 1, accuracy: 0.001)
        input[.middleMCP].y -= 0.065
        input[.ringMCP].y -= 0.065
        let tilted = try XCTUnwrap(VRMHandPose(input, mirrored: true, aspect: 16 / 9))
        XCTAssertGreaterThan(tilted.orientation.act(up).z, 0.7)
        input[.ringMCP] = .zero
        XCTAssertNil(VRMHandPose(input, mirrored: false, aspect: 16 / 9))
    }

    func testWristMatchesPreviewAcrossFramingAndPalmTurns() async throws {
        let renderer = VRMAvatarRenderer()
        let url = try XCTUnwrap(Bundle(for: VRMAvatarRenderer.self).url(forResource: "default_avatar", withExtension: "vrm"))
        try await renderer.loadModel(from: url)
        defer { renderer.cleanup() }
        let camera = try XCTUnwrap(renderer.cameraNode)
        let rig = try XCTUnwrap(renderer.vrmNode)
        let component = try XCTUnwrap(camera.components[PerspectiveCameraComponent.self])
        let tangent = tan(component.fieldOfViewInDegrees * .pi / 360)
        let aspect = Float(renderer.outputSize.width / renderer.outputSize.height)
        var data = BlendshapeData.empty
        data.isFaceDetected = true
        data.faceBounds = SIMD4(0.38, 0.4, 0.25, 0.31)
        data.headTranslation = SIMD3(0.04, 0.02, 0.02)
        for mirrored in [false, true] {
            renderer.mirrorMode = mirrored
            let wrist = try XCTUnwrap(rig.entity(for: mirrored ? .rightHand : .leftHand))
            let index = try XCTUnwrap(rig.entity(for: mirrored ? .rightIndexProximal : .leftIndexProximal))
            let little = try XCTUnwrap(rig.entity(for: mirrored ? .rightLittleProximal : .leftLittleProximal))
            for zoom: Float in [0.85, 1.2, 1.55] {
                renderer.cameraZoom = zoom
                renderer.cameraHeightOffset = (zoom - 1.2) * 0.1
                renderer.updateCamera()
                for width: Float in [1, 0.25, -1] {
                    data.leftHand = hand(folded: [])
                    for key in HandJoint.allCases {
                        data.leftHand[key].x = 0.68 + (data.leftHand[key].x - 0.68) * width
                    }
                    renderer.updateBlendshapes(data)
                    for _ in 0 ..< 60 { renderer.updatePose() }
                    let p = wrist.position(relativeTo: camera)
                    let halfHeight = -p.z * tangent
                    XCTAssertEqual(0.5 + p.x / (2 * halfHeight * aspect), mirrored ? 0.32 : 0.68, accuracy: 0.002)
                    XCTAssertEqual(0.5 + p.y / (2 * halfHeight), 0.43, accuracy: 0.002)
                    let across = simd_normalize(index.position(relativeTo: nil) - little.position(relativeTo: nil))
                    if width == 0.25 {
                        XCTAssertGreaterThan(abs(across.z), 0.8)
                    } else {
                        XCTAssertGreaterThan(across.x * width * (mirrored ? 1 : -1), 0.9)
                    }
                }
            }
        }
    }

    func testFingersFollowTheirOwnLandmarksAndRelax() async throws {
        let renderer = VRMAvatarRenderer()
        let url = try XCTUnwrap(Bundle(for: VRMAvatarRenderer.self).url(forResource: "default_avatar", withExtension: "vrm"))
        try await renderer.loadModel(from: url)
        defer { renderer.cleanup() }
        let rig = try XCTUnwrap(renderer.vrmNode)
        let left: [HumanoidBone] = [
            .leftThumbMetacarpal, .leftThumbProximal, .leftThumbDistal,
            .leftIndexProximal, .leftIndexIntermediate, .leftIndexDistal,
            .leftMiddleProximal, .leftMiddleIntermediate, .leftMiddleDistal,
            .leftRingProximal, .leftRingIntermediate, .leftRingDistal,
            .leftLittleProximal, .leftLittleIntermediate, .leftLittleDistal
        ]
        let right: [HumanoidBone] = [
            .rightThumbMetacarpal, .rightThumbProximal, .rightThumbDistal,
            .rightIndexProximal, .rightIndexIntermediate, .rightIndexDistal,
            .rightMiddleProximal, .rightMiddleIntermediate, .rightMiddleDistal,
            .rightRingProximal, .rightRingIntermediate, .rightRingDistal,
            .rightLittleProximal, .rightLittleIntermediate, .rightLittleDistal
        ]
        let joints = try (left + right).map { try XCTUnwrap(rig.entity(for: $0)) }
        let rest = joints.map(\.orientation)
        func angle(_ index: Int) -> Float {
            (joints[index].orientation * rest[index].inverse).angle
        }
        func settle(_ data: BlendshapeData) {
            renderer.updateBlendshapes(data)
            for _ in 0 ..< 60 { renderer.updatePose() }
        }
        renderer.mirrorMode = false
        var data = BlendshapeData.empty
        data.leftHand = hand(folded: [.thumbCMC, .middleMCP, .ringMCP, .littleMCP])
        data.rightHand = hand(folded: [.indexMCP], right: true)
        settle(data)
        for i in joints.indices {
            let folded = i < 15 ? !(3 ... 5).contains(i) : (18 ... 20).contains(i)
            if folded {
                XCTAssertGreaterThan(angle(i), 0.25, "\((left + right)[i])")
            } else {
                XCTAssertLessThan(angle(i), 0.15, "\((left + right)[i])")
            }
        }
        let wrist = try XCTUnwrap(rig.entity(for: .leftHand))
        let position = wrist.position(relativeTo: nil)
        let curled = joints[8].position(relativeTo: nil)
        XCTAssertGreaterThan(curled.z, joints[6].position(relativeTo: nil).z)

        data.leftHand.setConfidence(0.01, for: .middleTip)
        settle(data)
        XCTAssertLessThan(angle(7), 0.01)
        XCTAssertGreaterThan(angle(10), 0.25)
        XCTAssertLessThan(simd_distance(position, wrist.position(relativeTo: nil)), 0.001)
        renderer.mirrorMode = true
        settle(data)
        XCTAssertGreaterThan(angle(4), 0.25)
        XCTAssertLessThan(angle(19), 0.01)
        XCTAssertGreaterThan(angle(25), 0.25)
        settle(.empty)
        for i in joints.indices { XCTAssertLessThan(angle(i), 0.01) }
        settle(data)
        renderer.isHandIKEnabled = false
        settle(data)
        for i in joints.indices { XCTAssertLessThan(angle(i), 0.01) }
    }

    func hand(folded: Set<HandJoint>, right: Bool = false) -> HandData {
        var result = HandData()
        result.isDetected = true
        let base = SIMD2<Float>(0.68, 0.43)
        result[.wrist] = base
        let fingers: [[HandJoint]] = [
            [.indexMCP, .indexPIP, .indexDIP, .indexTip],
            [.middleMCP, .middlePIP, .middleDIP, .middleTip],
            [.ringMCP, .ringPIP, .ringDIP, .ringTip],
            [.littleMCP, .littlePIP, .littleDIP, .littleTip]
        ]
        for (i, finger) in fingers.enumerated() {
            let knuckle = base + SIMD2((Float(i) - 1.5) * 0.02, 0.12)
            let offsets: [Float] = folded.contains(finger[0]) ? [0, 0.025, 0, -0.04] : [0, 0.05, 0.09, 0.12]
            for (joint, offset) in zip(finger, offsets) { result[joint] = knuckle + SIMD2(0, offset) }
        }
        let tuck = folded.contains(.thumbCMC)
        result[.thumbCMC] = base + SIMD2(-0.02, 0.03)
        result[.thumbMP] = base + (tuck ? SIMD2(-0.025, 0.065) : SIMD2(-0.04, 0.065))
        result[.thumbIP] = base + (tuck ? SIMD2(-0.01, 0.09) : SIMD2(-0.06, 0.1))
        result[.thumbTip] = base + (tuck ? SIMD2(0.02, 0.09) : SIMD2(-0.08, 0.135))
        for joint in HandJoint.allCases {
            result.setConfidence(1, for: joint)
            if right { result[joint].x = 1 - result[joint].x }
        }
        return result
    }
}
