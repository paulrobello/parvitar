// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreGraphics
import Foundation
import simd

struct CalibrationArcadeResult: Equatable {
    let totalScore: Int
    let confidence: Double
    let completedPoints: Set<ProceduralHandCalibrationPoint>
    let timedOut: Bool
    let aborted: Bool
}

struct CalibrationArcadeEvent {
    var capturedPoint: ProceduralHandCalibrationPoint?
    var captureFailedPoint: ProceduralHandCalibrationPoint?
    var finishedResult: CalibrationArcadeResult?
}

/// Guided calibration sequence that captures one point every few seconds.
struct CalibrationArcadeSession {
    static let orderedPoints: [ProceduralHandCalibrationPoint] = [.top, .left, .right, .chin]

    let duration: TimeInterval
    let pointDuration: TimeInterval
    let requiredSamples: Int
    let spreadTolerance: CGFloat
    let maxCaptureRetries: Int

    private(set) var isRunning = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var totalScore = 0
    private(set) var pointScores: [ProceduralHandCalibrationPoint: Int] = [:]
    private(set) var pointStability: [ProceduralHandCalibrationPoint: Double] = [:]
    private(set) var holdProgress: Double = 0
    private(set) var lastRelativeWrist: CGPoint?

    private var activePointIndex = 0
    private var startTime: TimeInterval?
    private var pointStartedAt: TimeInterval?
    private var pointSamples: [CGPoint] = []
    private(set) var retriesUsedForActivePoint = 0

    init(
        duration: TimeInterval = 14.0,
        pointDuration: TimeInterval = 3.0,
        requiredSamples: Int = 8,
        spreadTolerance: CGFloat = 0.35,
        maxCaptureRetries: Int = 2
    ) {
        self.duration = duration
        self.pointDuration = pointDuration
        self.requiredSamples = requiredSamples
        self.spreadTolerance = spreadTolerance
        self.maxCaptureRetries = max(0, maxCaptureRetries)
    }

    var remainingTime: TimeInterval {
        max(0, duration - elapsed)
    }

    var activePoint: ProceduralHandCalibrationPoint? {
        guard isRunning, activePointIndex < Self.orderedPoints.count else { return nil }
        return Self.orderedPoints[activePointIndex]
    }

    var completedPoints: Set<ProceduralHandCalibrationPoint> {
        Set(pointScores.keys)
    }

    var retriesRemainingForActivePoint: Int {
        max(0, maxCaptureRetries - retriesUsedForActivePoint)
    }

    mutating func start(at now: TimeInterval) {
        isRunning = true
        elapsed = 0
        totalScore = 0
        pointScores.removeAll()
        pointStability.removeAll()
        holdProgress = 0
        lastRelativeWrist = nil
        activePointIndex = 0
        startTime = now
        pointStartedAt = now
        pointSamples.removeAll()
        retriesUsedForActivePoint = 0
    }

    mutating func cancel() {
        isRunning = false
        elapsed = 0
        holdProgress = 0
        activePointIndex = 0
        startTime = nil
        pointStartedAt = nil
        pointSamples.removeAll()
        lastRelativeWrist = nil
        retriesUsedForActivePoint = 0
    }

    mutating func step(
        now: TimeInterval,
        relativeWrist: CGPoint?,
        capturePoint: (ProceduralHandCalibrationPoint) -> Bool
    ) -> CalibrationArcadeEvent {
        guard
            isRunning,
            let startTime,
            let pointStartedAt
        else { return CalibrationArcadeEvent() }
        elapsed = max(0, now - startTime)
        lastRelativeWrist = relativeWrist

        if elapsed >= duration {
            return finish(timedOut: true)
        }

        guard let point = activePoint else {
            return finish(timedOut: false)
        }

        if let relativeWrist {
            pointSamples.append(relativeWrist)
        }

        let elapsedOnPoint = max(0, now - pointStartedAt)
        holdProgress = min(1.0, elapsedOnPoint / max(0.001, pointDuration))
        guard elapsedOnPoint >= pointDuration else {
            return CalibrationArcadeEvent()
        }

        guard capturePoint(point) else {
            retriesUsedForActivePoint += 1

            if retriesUsedForActivePoint <= maxCaptureRetries {
                resetActivePointTiming(at: now)
                return CalibrationArcadeEvent(captureFailedPoint: point)
            }

            var abortEvent = finish(timedOut: false, aborted: true)
            abortEvent.captureFailedPoint = point
            return abortEvent
        }

        let stability = Self.stabilityScore(
            samples: pointSamples,
            spreadTolerance: spreadTolerance,
            requiredSamples: requiredSamples
        )
        let pointScore = Self.scoreForStability(stability)
        pointScores[point] = pointScore
        pointStability[point] = stability
        totalScore = pointScores.values.reduce(0, +)

        advanceToNextPoint(at: now)

        if activePointIndex >= Self.orderedPoints.count {
            var event = finish(timedOut: false, aborted: false)
            event.capturedPoint = point
            return event
        }

        return CalibrationArcadeEvent(capturedPoint: point)
    }

    private mutating func finish(timedOut: Bool, aborted: Bool = false) -> CalibrationArcadeEvent {
        isRunning = false
        holdProgress = 0
        startTime = nil
        pointStartedAt = nil
        pointSamples.removeAll()
        retriesUsedForActivePoint = 0
        let confidence = Self.confidenceScore(
            totalScore: totalScore,
            completedCount: pointScores.count,
            maxScore: 25 * Self.orderedPoints.count
        )
        return CalibrationArcadeEvent(
            finishedResult: CalibrationArcadeResult(
                totalScore: totalScore,
                confidence: confidence,
                completedPoints: Set(pointScores.keys),
                timedOut: timedOut,
                aborted: aborted
            )
        )
    }

    private mutating func advanceToNextPoint(at now: TimeInterval) {
        activePointIndex += 1
        pointStartedAt = activePointIndex < Self.orderedPoints.count ? now : nil
        pointSamples.removeAll()
        holdProgress = 0
        retriesUsedForActivePoint = 0
    }

    private mutating func resetActivePointTiming(at now: TimeInterval) {
        pointStartedAt = now
        pointSamples.removeAll()
        holdProgress = 0
    }

    static func relativeTargetPosition(for point: ProceduralHandCalibrationPoint) -> CGPoint {
        let horizontalRadius: CGFloat = 1.2
        return switch point {
        case .top:
            CGPoint(x: 0, y: 1)
        case .left:
            CGPoint(x: -horizontalRadius, y: 0)
        case .right:
            CGPoint(x: horizontalRadius, y: 0)
        case .chin:
            CGPoint(x: 0, y: -1)
        }
    }

    static func relativeWristPosition(from data: BlendshapeData) -> CGPoint? {
        guard data.isFaceDetected else { return nil }
        let bounds = data.faceBounds
        guard bounds.z > 0.01, bounds.w > 0.01 else { return nil }
        guard let wrist = referenceWrist(from: data) else { return nil }

        let center = SIMD2<Float>(
            bounds.x + bounds.z * 0.5,
            bounds.y + bounds.w * 0.5
        )
        let radius = max(0.001, min(bounds.z, bounds.w) * 0.5)
        return CGPoint(
            x: CGFloat((wrist.x - center.x) / radius),
            y: CGFloat((wrist.y - center.y) / radius)
        )
    }

    static func referenceWrist(from data: BlendshapeData) -> SIMD2<Float>? {
        let left = data.leftHand
        let right = data.rightHand

        let leftWrist = left[.wrist]
        let rightWrist = right[.wrist]
        let leftValid = left.isDetected && leftWrist != .zero
        let rightValid = right.isDetected && rightWrist != .zero

        if leftValid, !rightValid { return leftWrist }
        if rightValid, !leftValid { return rightWrist }
        if !leftValid, !rightValid { return nil }

        let bounds = data.faceBounds
        let faceCenter = SIMD2<Float>(
            bounds.x + bounds.z * 0.5,
            bounds.y + bounds.w * 0.5
        )
        let leftDistance = simd_length(leftWrist - faceCenter)
        let rightDistance = simd_length(rightWrist - faceCenter)
        return leftDistance < rightDistance ? leftWrist : rightWrist
    }

    static func stabilityScore(
        samples: [CGPoint],
        spreadTolerance: CGFloat,
        requiredSamples: Int
    ) -> Double {
        guard !samples.isEmpty else { return 0 }

        let count = CGFloat(samples.count)
        let centroid = CGPoint(
            x: samples.reduce(0) { $0 + $1.x } / CGFloat(count),
            y: samples.reduce(0) { $0 + $1.y } / CGFloat(count)
        )

        let meanSpread = samples
            .map { hypot($0.x - centroid.x, $0.y - centroid.y) }
            .reduce(0, +) / count

        let stability = clamp01(1 - (meanSpread / max(0.001, spreadTolerance)))
        let sampleConfidence = clamp01(count / CGFloat(max(1, requiredSamples)))

        let combined = stability * 0.8 + sampleConfidence * 0.2
        return Double(clamp01(combined))
    }

    static func scoreForStability(_ stability: Double) -> Int {
        Int((max(0, min(1, stability)) * 25.0).rounded())
    }

    static func confidenceScore(
        totalScore: Int,
        completedCount: Int,
        maxScore: Int
    ) -> Double {
        guard maxScore > 0 else { return 0 }
        let quality = Double(totalScore) / Double(maxScore)
        let completion = Double(completedCount) / Double(orderedPoints.count)
        return max(0, min(1, quality * 0.85 + completion * 0.15))
    }
}

private func clamp01(_ value: CGFloat) -> CGFloat {
    max(0, min(1, value))
}
