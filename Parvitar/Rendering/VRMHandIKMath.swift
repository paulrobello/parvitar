// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd

/// Math utilities for approximating VRM hand targets and two-bone arm IK.
enum VRMHandIKMath {
    struct ChainSolution: Sendable {
        var elbow: SIMD3<Float>
        var wrist: SIMD3<Float>
    }

    struct FrontView {
        let position: SIMD3<Float>
        let orientation: simd_quatf
        let verticalFOV: Float
        let aspect: Float

        /// Intersect the preview ray with the estimated hand plane in front of the body.
        func wristTarget(
            wrist: SIMD2<Float>,
            shoulderZ: Float,
            armLength: Float,
            mirrorMode: Bool,
            palmSpan: Float
        ) -> SIMD3<Float> {
            // A large palm can be a bent arm near the face. Keep depth proportional to the rig's reach.
            let depth = clamp(0.42 + (palmSpan - 0.08) * 0.9, min: 0.35, max: 0.48)
            let planeZ = min(shoulderZ + armLength * depth, position.z - armLength * 0.15)
            let x = (wrist.x * 2 - 1) * (mirrorMode ? -1 : 1)
            let y = wrist.y * 2 - 1
            let tangent = tan(verticalFOV * 0.5)
            let ray = orientation.act(SIMD3(x * aspect * tangent, y * tangent, -1))
            return position + ray * ((planeZ - position.z) / ray.z)
        }
    }

    static func elbowPole(offset: SIMD3<Float>, upperLength: Float, isLeft: Bool) -> SIMD3<Float> {
        let side: Float = isLeft ? 1 : -1
        // Low wrists need clearance beside the torso. As the hand reaches out, let the elbow hang below it.
        let drop = max(0, -offset.y)
        let reach = max(0, side * offset.x)
        let outward = clamp(0.8 + 1.5 * (drop - reach) / upperLength, min: 0.15, max: 1.5)
        return SIMD3(side * outward, -1, 0)
    }

    /// Solves a two-bone chain for shoulder->elbow->wrist with clamped reach.
    static func solveTwoBone(
        shoulder: SIMD3<Float>,
        target: SIMD3<Float>,
        upperLength: Float,
        lowerLength: Float,
        bendSign: Float,
        pole: SIMD3<Float> = SIMD3<Float>(0, 1, 0)
    ) -> ChainSolution? {
        let minLength: Float = 0.0001
        guard upperLength > minLength, lowerLength > minLength else { return nil }

        let shoulderToTarget = target - shoulder
        let direction = normalizeSafe(shoulderToTarget, fallback: SIMD3<Float>(0, -1, 0))
        let maxReach = max(minLength, upperLength + lowerLength - 0.0005)
        let minReach = max(minLength, abs(upperLength - lowerLength) + 0.0005)
        let rawDistance = simd_length(shoulderToTarget)
        let distance = clamp(rawDistance, min: minReach, max: maxReach)
        let wrist = shoulder + direction * distance

        let poleDirection = normalizeSafe(pole, fallback: SIMD3<Float>(0, 1, 0))
        var side = simd_cross(direction, poleDirection)
        if simd_length_squared(side) < minLength {
            side = simd_cross(direction, SIMD3<Float>(1, 0, 0))
        }
        side = normalizeSafe(side, fallback: SIMD3<Float>(0, 0, 1))
        var bendDirection = simd_cross(side, direction)
        bendDirection = normalizeSafe(bendDirection, fallback: SIMD3<Float>(0, 1, 0))
        bendDirection *= bendSign >= 0 ? 1 : -1

        let d2 = distance * distance
        let a = (upperLength * upperLength - lowerLength * lowerLength + d2) / (2 * distance)
        let h2 = max(0, upperLength * upperLength - a * a)
        let h = sqrt(h2)

        let base = shoulder + direction * a
        let elbow = base + bendDirection * h

        return ChainSolution(elbow: elbow, wrist: wrist)
    }

    static func clamp(_ value: Float, min: Float, max: Float) -> Float {
        Swift.min(Swift.max(value, min), max)
    }

    static func normalizeSafe(_ vector: SIMD3<Float>, fallback: SIMD3<Float>) -> SIMD3<Float> {
        let length2 = simd_length_squared(vector)
        guard length2 > 1.0e-8 else { return fallback }
        return vector / sqrt(length2)
    }
}
