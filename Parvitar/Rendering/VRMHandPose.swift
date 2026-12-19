// SPDX-License-Identifier: MIT

import RealityKit
import simd
import VRMRealityKit

/// Palm-relative motion from Vision's image-space landmarks.
struct VRMHandPose {
    let orientation: simd_quatf
    let palmSpan: Float
    private let hand: HandData
    private let scale: SIMD2<Float>
    private let along: SIMD2<Float>
    private let across: SIMD2<Float>
    private let length: Float

    init?(_ hand: HandData, mirrored: Bool, aspect: Float) {
        let scale = SIMD2<Float>(mirrored ? -aspect : aspect, 1)
        let knuckles: [HandJoint] = [.indexMCP, .middleMCP, .ringMCP, .littleMCP]
        let visible = knuckles.indices.filter { hand[knuckles[$0]] != .zero && (hand.confidences[knuckles[$0]] ?? 1) >= 0.2 }
        guard let first = visible.first, let last = visible.last, first != last else { return nil }

        // Estimate the outer knuckles from the widest reliable pair during partial occlusion.
        let start = (hand[knuckles[first]] - hand[.wrist]) * scale
        let step = (hand[knuckles[last]] - hand[knuckles[first]]) * scale / Float(last - first)
        let center = start + step * (1.5 - Float(first))
        let length = simd_length(center)
        guard length > 0.001 else { return nil }
        let along = center / length
        let perpendicular = SIMD2(along.y, -along.x)
        let width = simd_dot(-3 * step, perpendicular)
        // As the palm turns edge-on, projected width shrinks. The thumb edge is assumed to recede.
        let projection = min(1, max(-1, width / (0.75 * length)))
        let x = SIMD3(perpendicular * projection, -sqrt(max(0, 1 - projection * projection)))
        // A foreshortened wrist-to-knuckle line suggests the fingers point toward the lens.
        let pitch = max(0.5, length / max(length, abs(width)))
        let y = SIMD3(along * pitch, sqrt(max(0, 1 - pitch * pitch)))
        orientation = simd_quatf(simd_float3x3(columns: (x, y, simd_cross(x, y))))
        palmSpan = max(abs(width), 0.75 * length) / aspect
        self.hand = hand
        self.scale = scale
        self.along = along
        across = perpendicular * (width < 0 ? -1 : 1)
        self.length = length
    }

    /// The first three angles bend the joints. The fourth spreads the finger at its base.
    fileprivate func angles(for landmarks: [HandJoint]) -> SIMD4<Float>? {
        guard landmarks.allSatisfy({ hand[$0] != .zero && hand.confidence(for: $0) >= 0.2 }) else { return nil }
        let base = hand[landmarks[0]]
        let first = (hand[landmarks[1]] - base) * scale
        let second = (hand[landmarks[2]] - hand[landmarks[1]]) * scale
        let third = (hand[landmarks[3]] - hand[landmarks[2]]) * scale
        let reach = first + second + third

        func bend(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            let denominator = simd_length(a) * simd_length(b)
            guard denominator > 1e-7 else { return 0 }
            return acos(min(1, max(-1, simd_dot(a, b) / denominator)))
        }

        if landmarks[0] == .thumbCMC {
            let opposition = min(1, max(0, (0.75 - simd_dot(reach, across) / length) / 1.1))
            return SIMD4(opposition * 0.95, min(0.85, bend(first, second)),
                         min(1.1, bend(second, third)), opposition * 0.45)
        }

        // A finger curling toward the camera can stay collinear in the image.
        let path = simd_length(first) + simd_length(second) + simd_length(third)
        let extensionRatio = simd_dot(reach, along) / max(path, length * 0.65)
        let curl = min(1, max(0, (0.93 - extensionRatio) / 1.05))
        let spread = atan2(simd_dot(first, across), simd_dot(first, along))
        return SIMD4(1.25 * curl, max(1.35 * curl, min(1.65, bend(first, second))),
                     max(0.8 * curl, min(1.1, bend(second, third))), min(0.45, max(-0.45, spread)) * (1 - curl))
    }
}

@MainActor
struct VRMFingerRig {
    private struct Joint {
        let entity: Entity
        let rest: simd_quatf
        let bend: SIMD3<Float>
        let spread: SIMD3<Float>
        let index: Int
    }

    private let landmarks: [HandJoint]
    private let joints: [Joint]

    static func capture(_ model: VRMEntity, palm: simd_quatf, isLeft: Bool) -> [Self] {
        let mappings: [([HandJoint], [HumanoidBone])] = [
            ([.thumbCMC, .thumbMP, .thumbIP, .thumbTip], isLeft
                ? [.leftThumbMetacarpal, .leftThumbProximal, .leftThumbDistal]
                : [.rightThumbMetacarpal, .rightThumbProximal, .rightThumbDistal]),
            ([.indexMCP, .indexPIP, .indexDIP, .indexTip], isLeft
                ? [.leftIndexProximal, .leftIndexIntermediate, .leftIndexDistal]
                : [.rightIndexProximal, .rightIndexIntermediate, .rightIndexDistal]),
            ([.middleMCP, .middlePIP, .middleDIP, .middleTip], isLeft
                ? [.leftMiddleProximal, .leftMiddleIntermediate, .leftMiddleDistal]
                : [.rightMiddleProximal, .rightMiddleIntermediate, .rightMiddleDistal]),
            ([.ringMCP, .ringPIP, .ringDIP, .ringTip], isLeft
                ? [.leftRingProximal, .leftRingIntermediate, .leftRingDistal]
                : [.rightRingProximal, .rightRingIntermediate, .rightRingDistal]),
            ([.littleMCP, .littlePIP, .littleDIP, .littleTip], isLeft
                ? [.leftLittleProximal, .leftLittleIntermediate, .leftLittleDistal]
                : [.rightLittleProximal, .rightLittleIntermediate, .rightLittleDistal])
        ]
        return mappings.map { landmarks, bones in
            let thumb = landmarks[0] == .thumbCMC
            let curlAxis = SIMD3<Float>(isLeft ? -1 : 1, 0, 0)
            let normal = SIMD3<Float>(0, 0, 1)
            let joints = bones.enumerated().compactMap { index, bone -> Joint? in
                guard let entity = model.entity(for: bone) else { return nil }
                // Each bone can have different authored axes, including on the same finger.
                let local = entity.orientation(relativeTo: nil).inverse * palm
                return Joint(entity: entity, rest: entity.orientation,
                             bend: local.act(thumb ? normal : curlAxis),
                             spread: local.act(thumb ? curlAxis : -normal), index: index)
            }
            return Self(landmarks: landmarks, joints: joints)
        }
    }

    func apply(_ pose: VRMHandPose?, blend: Float) {
        let angles = pose?.angles(for: landmarks) ?? .zero
        for joint in joints {
            let bend = simd_quatf(angle: angles[joint.index], axis: joint.bend)
            let spread = simd_quatf(angle: joint.index == 0 ? angles.w : 0, axis: joint.spread)
            joint.entity.orientation = simd_slerp(joint.entity.orientation, joint.rest * spread * bend, blend)
        }
    }
}
