// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import simd

/// Adaptive low-pass filter that reduces jitter while maintaining responsiveness.
///
/// The One Euro Filter is an adaptive low-pass filter that uses a low cutoff frequency
/// when the signal is changing slowly (reducing jitter) and automatically increases
/// the cutoff frequency as the signal changes faster (reducing lag).
///
/// Reference: https://cristal.univ-lille.fr/~casiez/1euro/
final class OneEuroFilter<T: OneEuroFilterable> {
    private var firstTime = true
    private var lastValue: T
    private var lastDerivative: T
    private var lastTimestamp: TimeInterval

    /// Minimum cutoff frequency in Hz. Lower values reduce jitter when still.
    var minCutoff: Float
    /// Speed coefficient. Higher values reduce lag during fast movement.
    var beta: Float
    /// Cutoff frequency for derivative smoothing in Hz.
    var dCutoff: Float

    init(initialValue: T = .zeroValue(), minCutoff: Float = 1.0, beta: Float = 0.0, dCutoff: Float = 1.0) {
        self.lastValue = initialValue
        self.lastDerivative = .zeroValue()
        self.lastTimestamp = 0
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    func filter(_ value: T, timestamp: TimeInterval) -> T {
        // Capture timestamps should be finite. Ignore malformed samples without
        // poisoning the filter's timing state for all subsequent frames.
        guard timestamp.isFinite else { return firstTime ? value : lastValue }

        if firstTime {
            firstTime = false
            lastValue = value
            lastTimestamp = timestamp
            return value
        }

        let dt = Float(timestamp - lastTimestamp)
        guard dt.isFinite, dt > 0 else {
            // A reordered frame must not leave the filter stuck behind its old
            // timestamp. Preserve the filtered value and resume timing here.
            if dt < 0 {
                lastTimestamp = timestamp
                lastDerivative = .zeroValue()
            }
            return lastValue
        }

        // 1. Calculate and filter the derivative (velocity)
        let derivative = (value - lastValue).scaled(by: 1.0 / dt)
        let dAlpha = alpha(dt: dt, cutoff: dCutoff)
        let filteredDerivative = lastDerivative + (derivative - lastDerivative).scaled(by: dAlpha)

        // 2. Calculate the adaptive cutoff frequency
        let cutoff = minCutoff + beta * filteredDerivative.magnitude()

        // 3. Filter the value
        let a = alpha(dt: dt, cutoff: cutoff)
        let filteredValue = lastValue + (value - lastValue).scaled(by: a)

        lastValue = filteredValue
        lastDerivative = filteredDerivative
        lastTimestamp = timestamp

        return filteredValue
    }

    private func alpha(dt: Float, cutoff: Float) -> Float {
        guard dt.isFinite, dt > 0, cutoff.isFinite, cutoff > 0 else { return 1.0 }
        let tau = 1.0 / (2.0 * .pi * cutoff)
        return dt / (dt + tau)
    }

    func reset() {
        firstTime = true
        lastValue = .zeroValue()
        lastDerivative = .zeroValue()
        lastTimestamp = 0
    }
}

// MARK: - Protocols and Extensions

protocol OneEuroFilterable {
    static func + (lhs: Self, rhs: Self) -> Self
    static func - (lhs: Self, rhs: Self) -> Self
    func scaled(by factor: Float) -> Self
    func magnitude() -> Float
    static func zeroValue() -> Self
}

extension Float: OneEuroFilterable {
    func scaled(by factor: Float) -> Float {
        self * factor
    }

    func magnitude() -> Float {
        abs(self)
    }

    static func zeroValue() -> Float {
        0.0
    }
}

extension SIMD2: OneEuroFilterable where Scalar == Float {
    func scaled(by factor: Float) -> SIMD2<Float> {
        self * factor
    }

    func magnitude() -> Float {
        simd_length(self)
    }

    static func zeroValue() -> SIMD2<Float> {
        .zero
    }
}

extension SIMD3: OneEuroFilterable where Scalar == Float {
    func scaled(by factor: Float) -> SIMD3<Float> {
        self * factor
    }

    func magnitude() -> Float {
        simd_length(self)
    }

    static func zeroValue() -> SIMD3<Float> {
        .zero
    }
}

typealias OneEuroFilter1D = OneEuroFilter<Float>
typealias OneEuroFilter2D = OneEuroFilter<SIMD2<Float>>
typealias OneEuroFilter3D = OneEuroFilter<SIMD3<Float>>
