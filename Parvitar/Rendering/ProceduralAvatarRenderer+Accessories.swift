// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation

@MainActor
extension ProceduralAvatarRenderer {
    private func solveAnchoredRopeConstraints(
        rope: inout [RopeSegment],
        startAnchor: CGPoint,
        endAnchor: CGPoint,
        targetSegmentDist: CGFloat,
        iterations: Int
    ) {
        guard rope.count > 1 else { return }

        let segmentCount = rope.count
        for _ in 0 ..< iterations {
            rope[0].pos = startAnchor
            rope[segmentCount - 1].pos = endAnchor
            for index in 0 ..< (segmentCount - 1) {
                let p1 = rope[index].pos
                let p2 = rope[index + 1].pos
                let dx = p2.x - p1.x
                let dy = p2.y - p1.y
                let dist = sqrt(dx * dx + dy * dy)
                let diff = (targetSegmentDist - dist) / max(dist, 0.1)
                let offsetX = dx * diff * 0.5
                let offsetY = dy * diff * 0.5

                if index > 0 {
                    rope[index].pos.x -= offsetX
                    rope[index].pos.y -= offsetY
                }
                if index + 1 < segmentCount - 1 {
                    rope[index + 1].pos.x += offsetX
                    rope[index + 1].pos.y += offsetY
                }
            }
        }
    }

    func drawNecktie(in context: CGContext, faceRadius: CGFloat, _ featureOffset: CGPoint, velocity: CGPoint) {
        // Pin to bottom edge of head (chin area)
        // Use a fraction of featureOffset to move with face but stay on skull
        let start = CGPoint(x: featureOffset.x * 0.5, y: -faceRadius * 1.0 + featureOffset.y * 0.3)

        context.setStrokeColor(darkenedColor(necktieColor, by: 0.22).cgColor)
        context.setFillColor(necktieColor.cgColor)
        context.setLineWidth(3.0)

        updateRopePhysics(
            rope: &necktieRope,
            start: start,
            end: nil,
            config: RopeConfig(
                segmentCount: 6,
                gravity: -0.6,
                externalForce: velocity,
                externalForceScale: 0.2,
                friction: 0.86,
                targetSegmentDist: 24.0, // Twice as big
                interactWithHands: true
            )
        )

        // Draw the tie shape (diamond-ish)
        if necktieRope.count >= 2 {
            context.beginPath()
            // Forward pass (one side of tie)
            for index in 0 ..< necktieRope.count {
                let p = necktieRope[index].pos
                let t = CGFloat(index) / CGFloat(necktieRope.count - 1)
                // Width profile: starts narrow, widens, then narrows at tip (Twice as wide)
                let width = t < 0.2 ? 10.0 * (t / 0.2) : (t < 0.8 ? 24.0 : 24.0 * (1.0 - (t - 0.8) / 0.2))

                let dx = index > 0 ? p.x - necktieRope[index - 1].pos.x : 0
                let dy = index > 0 ? p.y - necktieRope[index - 1].pos.y : 1
                let len = max(sqrt(dx * dx + dy * dy), 0.1)
                let nx = -dy / len * width
                let ny = dx / len * width

                if index == 0 {
                    context.move(to: CGPoint(x: p.x + nx, y: p.y + ny))
                } else {
                    context.addLine(to: CGPoint(x: p.x + nx, y: p.y + ny))
                }
            }
            // Backward pass (other side of tie)
            for index in (0 ..< necktieRope.count).reversed() {
                let p = necktieRope[index].pos
                let t = CGFloat(index) / CGFloat(necktieRope.count - 1)
                let width = t < 0.2 ? 10.0 * (t / 0.2) : (t < 0.8 ? 24.0 : 24.0 * (1.0 - (t - 0.8) / 0.2))

                let dx = index > 0 ? p.x - necktieRope[index - 1].pos.x : 0
                let dy = index > 0 ? p.y - necktieRope[index - 1].pos.y : 1
                let len = max(sqrt(dx * dx + dy * dy), 0.1)
                let nx = -dy / len * width
                let ny = dx / len * width

                context.addLine(to: CGPoint(x: p.x - nx, y: p.y - ny))
            }
            context.closePath()
            context.fillPath()
            context.strokePath()
        }
    }

    func drawAntennae(in context: CGContext, faceRadius: CGFloat, _ featureOffset: CGPoint, velocity: CGPoint) {
        context.setStrokeColor(antennaColor.cgColor)
        context.setFillColor(antennaColor.cgColor)
        context.setLineWidth(6.0) // Thicker

        // Pin to top sides of head
        // To simulate 3D perspective:
        // - As features move UP (looking up), the top of the head moves BACK and DOWN in 2D.
        let antennaeXOffset = featureOffset.x * 0.7
        let antennaeYOffset = -featureOffset.y * 0.4

        let leftStart = CGPoint(
            x: -faceRadius * 0.4 + antennaeXOffset,
            y: faceRadius * 0.8 + antennaeYOffset
        )
        let rightStart = CGPoint(
            x: faceRadius * 0.4 + antennaeXOffset,
            y: faceRadius * 0.8 + antennaeYOffset
        )

        // Add a "lean" force based on raw yaw and pitch
        let yaw = Float(currentData.headRotation.y)
        let pitch = Float(currentData.headRotation.x)
        let leanX = CGFloat(yaw) * 0.08
        let leanY = CGFloat(pitch) * 0.08

        updateRopePhysics(
            rope: &leftAntennaRope,
            start: leftStart,
            end: nil,
            config: RopeConfig(
                segmentCount: 5,
                gravity: 0.8,
                leanX: leanX,
                leanY: leanY,
                externalForce: velocity,
                externalForceScale: 0.3,
                friction: 0.88,
                targetSegmentDist: 30.0,
                interactWithHands: true
            )
        )

        updateRopePhysics(
            rope: &rightAntennaRope,
            start: rightStart,
            end: nil,
            config: RopeConfig(
                segmentCount: 5,
                gravity: 0.8,
                leanX: leanX,
                leanY: leanY,
                externalForce: velocity,
                externalForceScale: 0.3,
                friction: 0.88,
                targetSegmentDist: 30.0,
                interactWithHands: true
            )
        )

        func drawAntenna(rope: [RopeSegment]) {
            context.beginPath()
            context.move(to: rope[0].pos)
            for index in 1 ..< rope.count {
                context.addLine(to: rope[index].pos)
            }
            context.strokePath()

            // Tip ball
            if let last = rope.last {
                drawWobblyCircle(in: context, center: last.pos, radius: 10.0, onlyFill: true)
            }
        }

        drawAntenna(rope: leftAntennaRope)
        drawAntenna(rope: rightAntennaRope)
    }

    func drawEarrings(in context: CGContext, faceRadius: CGFloat, _ featureOffset: CGPoint, velocity: CGPoint) {
        context.setStrokeColor(earringsColor.cgColor)
        context.setFillColor(earringsColor.cgColor)
        context.setLineWidth(3.0)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Anchor near each side of the head with slight feature-following.
        let sideShiftX = featureOffset.x * 0.4
        let sideShiftY = featureOffset.y * 0.2
        let leftAnchor = CGPoint(
            x: -faceRadius * 1.01 + sideShiftX,
            y: -faceRadius * 0.06 + sideShiftY
        )
        let rightAnchor = CGPoint(
            x: faceRadius * 1.01 + sideShiftX,
            y: -faceRadius * 0.06 + sideShiftY
        )

        let earringConfig = RopeConfig(
            segmentCount: 5,
            gravity: -0.45,
            externalForce: velocity,
            externalForceScale: 0.12,
            friction: 0.9,
            targetSegmentDist: 14.0,
            interactWithHands: true
        )

        updateRopePhysics(
            rope: &leftEarringRope,
            start: leftAnchor,
            end: nil,
            config: earringConfig
        )
        updateRopePhysics(
            rope: &rightEarringRope,
            start: rightAnchor,
            end: nil,
            config: earringConfig
        )

        func drawEarring(rope: [RopeSegment]) {
            guard !rope.isEmpty else { return }
            context.beginPath()
            context.move(to: rope[0].pos)
            for index in 1 ..< rope.count {
                context.addLine(to: rope[index].pos)
            }
            context.strokePath()

            if let tip = rope.last?.pos {
                drawWobblyCircle(in: context, center: tip, radius: 6.0, onlyFill: true)
            }
        }

        drawEarring(rope: leftEarringRope)
        drawEarring(rope: rightEarringRope)
    }

    func drawNecklace(in context: CGContext, faceRadius: CGFloat, _ featureOffset: CGPoint, velocity: CGPoint) {
        context.setStrokeColor(necklaceColor.cgColor)
        context.setFillColor(necklaceColor.cgColor)
        context.setLineWidth(2.5)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let medallionRadius: CGFloat = 36.0
        let chainSegmentCount = 31

        // Side anchors lowered to sit on the head border near the lower cheeks.
        let shiftX = featureOffset.x * 0.35
        let shiftY = featureOffset.y * 0.25
        let leftAnchor = CGPoint(
            x: -faceRadius * 0.53 + shiftX * 0.75,
            y: -faceRadius * 0.95 + shiftY * 0.15
        )
        let rightAnchor = CGPoint(
            x: faceRadius * 0.53 + shiftX * 0.75,
            y: -faceRadius * 0.95 + shiftY * 0.15
        )
        let neckCenter = CGPoint(
            x: (leftAnchor.x + rightAnchor.x) * 0.5,
            y: (leftAnchor.y + rightAnchor.y) * 0.5
        )

        let chainSpan = hypot(rightAnchor.x - leftAnchor.x, rightAnchor.y - leftAnchor.y)
        let targetSegmentDist = (chainSpan / CGFloat(chainSegmentCount - 1)) * 1.25

        let maxNecklaceExtent = faceRadius * 1.8
        func ropeIsInvalid(_ rope: [RopeSegment]) -> Bool {
            for seg in rope {
                if !seg.pos.x.isFinite || !seg.pos.y.isFinite || !seg.prevPos.x.isFinite || !seg.prevPos.y.isFinite {
                    return true
                }
                if hypot(seg.pos.x - neckCenter.x, seg.pos.y - neckCenter.y) > maxNecklaceExtent {
                    return true
                }
            }
            return false
        }
        if ropeIsInvalid(necklaceRope) {
            necklaceRope.removeAll()
        }

        updateRopePhysics(
            rope: &necklaceRope,
            start: leftAnchor,
            end: rightAnchor,
            config: RopeConfig(
                segmentCount: chainSegmentCount,
                gravity: -0.12,
                externalForce: velocity,
                externalForceScale: 0.08,
                friction: 0.9,
                targetSegmentDist: targetSegmentDist,
                interactWithHands: false
            )
        )
        guard necklaceRope.count == chainSegmentCount else { return }

        // Treat the medallion as the heavy center link by applying extra downward pull
        // around the center, then resolving constraints.
        let centerIndex = chainSegmentCount / 2
        for index in 1 ..< (chainSegmentCount - 1) {
            let centerDistance = abs(CGFloat(index - centerIndex))
            let falloff = max(0.0, 1.0 - centerDistance / 5.0)
            if falloff > 0 {
                necklaceRope[index].pos.y += -0.75 * falloff
            }
        }

        solveAnchoredRopeConstraints(
            rope: &necklaceRope,
            startAnchor: leftAnchor,
            endAnchor: rightAnchor,
            targetSegmentDist: targetSegmentDist,
            iterations: 4
        )

        var medallionAttachPoint = necklaceRope[centerIndex].pos
        let minDrop = faceRadius * 0.10
        let maxDrop = faceRadius * 0.30
        let maxSway = faceRadius * 0.24
        var mdx = medallionAttachPoint.x - neckCenter.x
        var mdy = medallionAttachPoint.y - neckCenter.y
        if !mdx.isFinite || !mdy.isFinite {
            mdx = 0
            mdy = -minDrop
        }
        mdx = min(max(mdx, -maxSway), maxSway)
        mdy = min(max(mdy, -maxDrop), -minDrop)
        medallionAttachPoint = CGPoint(x: neckCenter.x + mdx, y: neckCenter.y + mdy)
        // Medallion body is suspended below the center chain link.
        var medallionPoint = CGPoint(
            x: medallionAttachPoint.x,
            y: medallionAttachPoint.y - medallionRadius * 0.92
        )
        // Only the medallion reacts to hands. Chain links remain non-interactive.
        applyHandInteraction(
            to: &medallionPoint,
            interactionRadius: medallionRadius * 1.25,
            forceScale: 24.0
        )

        // Feed medallion interaction back into the center "heavy" chain link.
        medallionAttachPoint = CGPoint(
            x: medallionPoint.x,
            y: medallionPoint.y + medallionRadius * 0.92
        )
        mdx = medallionAttachPoint.x - neckCenter.x
        mdy = medallionAttachPoint.y - neckCenter.y
        mdx = min(max(mdx, -maxSway), maxSway)
        mdy = min(max(mdy, -maxDrop), -minDrop)
        medallionAttachPoint = CGPoint(x: neckCenter.x + mdx, y: neckCenter.y + mdy)
        necklaceRope[centerIndex].pos = medallionAttachPoint
        medallionPoint = CGPoint(
            x: medallionAttachPoint.x,
            y: medallionAttachPoint.y - medallionRadius * 0.92
        )

        // Re-solve constraints so the rest of chain follows the interacted medallion.
        solveAnchoredRopeConstraints(
            rope: &necklaceRope,
            startAnchor: leftAnchor,
            endAnchor: rightAnchor,
            targetSegmentDist: targetSegmentDist,
            iterations: 2
        )
        necklaceRope[centerIndex].pos = medallionAttachPoint

        func drawLoop(from p1: CGPoint, to p2: CGPoint) {
            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let dist = max(sqrt(dx * dx + dy * dy), 0.1)
            let angle = atan2(dy, dx)
            let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
            let stretchFactor = min(1.35, max(0.9, dist / max(targetSegmentDist, 0.1)))
            let loopWidth: CGFloat = 25.0 * stretchFactor
            let loopHeight: CGFloat = 11.25

            context.saveGState()
            context.translateBy(x: mid.x, y: mid.y)
            context.rotate(by: angle)
            context.strokeEllipse(in: CGRect(
                x: -loopWidth * 0.5,
                y: -loopHeight * 0.5,
                width: loopWidth,
                height: loopHeight
            ))
            context.restoreGState()
        }

        for index in 0 ..< (chainSegmentCount - 1) {
            drawLoop(from: necklaceRope[index].pos, to: necklaceRope[index + 1].pos)
        }

        context.setLineWidth(2.0)
        let medallionRect = CGRect(
            x: medallionPoint.x - medallionRadius,
            y: medallionPoint.y - medallionRadius,
            width: medallionRadius * 2,
            height: medallionRadius * 2
        )
        context.fillEllipse(in: medallionRect)
        context.strokeEllipse(in: medallionRect)
        context.saveGState()
        context.setFillColor(headFillColor.cgColor)
        let centerCutout = CGRect(
            x: medallionPoint.x - 12.0,
            y: medallionPoint.y - 12.0,
            width: 24.0,
            height: 24.0
        )
        context.fillEllipse(in: centerCutout)
        context.restoreGState()
    }
}
