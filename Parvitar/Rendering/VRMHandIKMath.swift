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

    /// Maps a normalized wrist coordinate from Vision space into a 3D target near the shoulder.
    static func wristTarget(
        wrist: SIMD2<Float>,
        shoulderWorld: SIMD3<Float>,
        modelHeight: Float,
        mirrorMode: Bool,
        palmSpan: Float
    ) -> SIMD3<Float> {
        let horizontalReach = modelHeight * 0.34
        let verticalReach = modelHeight * 0.28
        let depthReach = modelHeight * 0.18

        var xOffset = (wrist.x - 0.5) * 2.0 * horizontalReach
        if mirrorMode {
            xOffset = -xOffset
        }

        let yOffset = (wrist.y - 0.35) * verticalReach
        let depthFactor = clamp((palmSpan - 0.08) * 5.0, min: -0.6, max: 1.0)
        let zOffset = depthFactor * depthReach + modelHeight * 0.03

        return SIMD3<Float>(
            shoulderWorld.x + xOffset,
            shoulderWorld.y + yOffset,
            shoulderWorld.z + zOffset
        )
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

        var shoulderToTarget = target - shoulder
        if simd_length_squared(shoulderToTarget) < minLength {
            shoulderToTarget = SIMD3<Float>(0, -1, 0)
        }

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
