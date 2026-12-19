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

    /// The input image spans both arms. Its center belongs to the torso, even for a single detected wrist.
    static func wristTarget(
        wrist: SIMD2<Float>,
        shoulderCenter: SIMD3<Float>,
        modelHeight: Float,
        mirrorMode: Bool,
        palmSpan: Float,
        faceBounds: SIMD4<Float> = .zero
    ) -> SIMD3<Float> {
        var center = SIMD2<Float>(0.5, 0.35)
        if faceBounds.z > 0.01, faceBounds.w > 0.01 {
            center = SIMD2(faceBounds.x + faceBounds.z * 0.5, faceBounds.y - faceBounds.w * 0.25)
        }
        // Both VRM versions face +Z after loading. Palm width only estimates depth.
        let depth = clamp(0.12 + (palmSpan - 0.08) * 0.6, min: 0.09, max: 0.18)
        return shoulderCenter + modelHeight * SIMD3<Float>(
            (wrist.x - center.x) * (mirrorMode ? -0.68 : 0.68),
            (wrist.y - center.y) * 0.38,
            depth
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
