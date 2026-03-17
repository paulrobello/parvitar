// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import simd

@MainActor
extension ProceduralAvatarRenderer {
    private var wireframeFingerJoints: [[HandJoint]] {
        [
            [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
            [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
            [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
            [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
            [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip]
        ]
    }

    private func clampedHandSizeScale() -> (size: CGFloat, scale: CGFloat) {
        let handSize = max(0.5, min(2.5, handSizeMultiplier))
        let handScale = max(0.12, min(0.8, 0.33 * handSize))
        return (size: handSize, scale: handScale)
    }

    private func scaledHandJoint(
        _ joint: HandJoint,
        hand: HandData,
        size: CGSize,
        wristPos: CGPoint,
        handScale: CGFloat
    ) -> CGPoint? {
        guard let mapped = mapVisionPointToAvatarSpace(hand[joint], size: size) else { return nil }
        return interpolate(from: wristPos, to: mapped, fraction: handScale)
    }

    func drawArms(in context: CGContext, size: CGSize, faceRadius: CGFloat, featureOffset: CGPoint) {
        context.setStrokeColor(color.cgColor)
        let armThickness = max(0.5, min(3.0, armThicknessMultiplier))
        context.setLineWidth(4.0 * armThickness)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let leftArm = ArmParams(
            size: size,
            hand: currentData.leftHand,
            isLeft: true,
            faceRadius: faceRadius,
            featureOffset: featureOffset
        )
        drawArm(in: context, params: leftArm)

        let rightArm = ArmParams(
            size: size,
            hand: currentData.rightHand,
            isLeft: false,
            faceRadius: faceRadius,
            featureOffset: featureOffset
        )
        drawArm(in: context, params: rightArm)
    }

    struct ArmParams {
        var size: CGSize
        var hand: HandData
        var isLeft: Bool
        var faceRadius: CGFloat
        var featureOffset: CGPoint
    }

    struct FingerSpec {
        var root: HandJoint
        var tip: HandJoint
        var width: CGFloat
        var reach: CGFloat
    }

    func drawArm(in context: CGContext, params: ArmParams) {
        guard let wristPos = calculateWristPos(hand: params.hand, size: params.size) else { return }

        // Side of head position (anchor 1)
        let headSideX = (params.isLeft ? params.faceRadius : -params.faceRadius) + params.featureOffset.x
        let headSideY = params.featureOffset.y
        let headSidePos = CGPoint(x: headSideX, y: headSideY)

        updateAndDrawRope(in: context, from: headSidePos, to: wristPos, isLeft: params.isLeft)
    }

    func applyHandInteraction(
        to pos: inout CGPoint,
        interactionRadius: CGFloat = 15.0,
        forceScale: CGFloat = 20.0
    ) {
        let roll = CGFloat(currentData.headRotation.z)
        let renderSize = CGSize(width: outputSize.width, height: outputSize.height)

        // If mirroring, we must flip the roll and hand X to match the mirrored coordinate space
        let effectiveRoll = mirrorMode ? -roll : roll
        let cosR = cos(-effectiveRoll)
        let sinR = sin(-effectiveRoll)

        func interact(with hand: HandData) {
            guard hand.isDetected else { return }
            // Check tips and knuckles (MCP) for better palm/hand coverage
            let jointsToCheck: [HandJoint] = [
                .wrist, .thumbTip, .indexTip, .middleTip, .ringTip, .littleTip,
                .indexMCP, .middleMCP, .ringMCP, .littleMCP, .thumbCMC
            ]

            for joint in jointsToCheck {
                guard let mappedHandPos = mapVisionPointToAvatarSpace(
                    hand[joint],
                    size: renderSize
                ) else { continue }

                var handX = mappedHandPos.x
                let handY = mappedHandPos.y

                if mirrorMode {
                    handX = -handX
                }

                let rotatedHandX = handX * cosR - handY * sinR
                let rotatedHandY = handX * sinR + handY * cosR

                let dx = pos.x - rotatedHandX
                let dy = pos.y - rotatedHandY
                let distSq = dx * dx + dy * dy

                if distSq < interactionRadius * interactionRadius {
                    let dist = sqrt(distSq)
                    let force = (interactionRadius - dist) / interactionRadius
                    pos.x += (dx / max(dist, 0.1)) * force * forceScale
                    pos.y += (dy / max(dist, 0.1)) * force * forceScale
                }
            }
        }

        interact(with: currentData.leftHand)
        interact(with: currentData.rightHand)
    }

    struct RopeConfig {
        var segmentCount: Int = 8
        // In this renderer coordinate space, +Y is up and -Y is down.
        var gravity: CGFloat = 0.5
        var leanX: CGFloat = 0
        var leanY: CGFloat = 0
        var externalForce: CGPoint = .zero
        var externalForceScale: CGFloat = 1.0
        var friction: CGFloat = 0.98
        var targetSegmentDist: CGFloat
        var interactWithHands: Bool = true
    }

    func updateRopePhysics(
        rope: inout [RopeSegment],
        start: CGPoint,
        end: CGPoint?,
        config: RopeConfig
    ) {
        if rope.isEmpty {
            for index in 0 ..< config.segmentCount {
                let t = CGFloat(index) / CGFloat(config.segmentCount - 1)
                // Determine direction based on gravity
                // gravity < 0 means UP (-Y), gravity > 0 means DOWN (+Y)
                let dirY: CGFloat = config.gravity < 0 ? -1.0 : 1.0

                let endPos = end ?? CGPoint(
                    x: start.x + config.leanX * CGFloat(index) * 5.0,
                    y: start.y + dirY * CGFloat(index) * config.targetSegmentDist
                )
                let pos = CGPoint(
                    x: start.x + (endPos.x - start.x) * t,
                    y: start.y + (endPos.y - start.y) * t
                )
                rope.append(RopeSegment(pos: pos, prevPos: pos))
            }
        }

        // Tiny oscillating wind to keep physics "awake"
        let wind = sin(CGFloat(frameCount) * 0.1) * 0.1

        for index in 0 ..< config.segmentCount {
            var seg = rope[index]
            let velocity = CGPoint(
                x: (seg.pos.x - seg.prevPos.x) * config.friction,
                y: (seg.pos.y - seg.prevPos.y) * config.friction
            )
            seg.prevPos = seg.pos

            // Apply velocities and forces
            // We multiply head velocity (externalForce) by segment index to create "whip" effect
            let inertiaMult = CGFloat(index) * 0.5
            seg.pos.x += velocity.x + config.leanX
                + config.externalForce.x * inertiaMult * config.externalForceScale + wind
            seg.pos.y += velocity.y + config.gravity + config.leanY
                + config.externalForce.y * inertiaMult * config.externalForceScale

            if config.interactWithHands {
                applyHandInteraction(to: &seg.pos)
            }

            rope[index] = seg
        }

        for _ in 0 ..< 5 {
            rope[0].pos = start
            if let end {
                rope[config.segmentCount - 1].pos = end
            }

            for index in 0 ..< (config.segmentCount - 1) {
                let p1 = rope[index].pos
                let p2 = rope[index + 1].pos
                let dx = p2.x - p1.x
                let dy = p2.y - p1.y
                let dist = sqrt(dx * dx + dy * dy)
                let diff = (config.targetSegmentDist - dist) / max(dist, 0.1)
                let offsetX = dx * diff * 0.5
                let offsetY = dy * diff * 0.5

                if index > 0 {
                    rope[index].pos.x -= offsetX
                    rope[index].pos.y -= offsetY
                }
                if index + 1 < (end != nil ? config.segmentCount - 1 : config.segmentCount) {
                    rope[index + 1].pos.x += offsetX
                    rope[index + 1].pos.y += offsetY
                }
            }
        }
    }

    func updateAndDrawRope(in context: CGContext, from start: CGPoint, to end: CGPoint, isLeft: Bool) {
        var rope = isLeft ? leftArmRope : rightArmRope
        let dist = sqrt(pow(end.x - start.x, 2) + pow(end.y - start.y, 2))
        let targetDist = dist / CGFloat(ropeSegmentCount - 1) * 1.1

        updateRopePhysics(
            rope: &rope,
            start: start,
            end: end,
            config: RopeConfig(
                segmentCount: ropeSegmentCount,
                gravity: armGravity,
                targetSegmentDist: targetDist,
                interactWithHands: true
            )
        )

        strokeSmoothedRope(in: context, rope: rope)

        if isLeft {
            leftArmRope = rope
        } else {
            rightArmRope = rope
        }
    }

    func strokeSmoothedRope(in context: CGContext, rope: [RopeSegment]) {
        guard rope.count > 1 else { return }

        if rope.count == 2 {
            context.beginPath()
            context.move(to: rope[0].pos)
            context.addLine(to: rope[1].pos)
            context.strokePath()
            return
        }

        context.beginPath()
        context.move(to: rope[0].pos)

        for index in 1 ..< (rope.count - 1) {
            let current = rope[index].pos
            let next = rope[index + 1].pos
            let mid = CGPoint(
                x: (current.x + next.x) * 0.5,
                y: (current.y + next.y) * 0.5
            )
            context.addQuadCurve(to: mid, control: current)
        }

        let penultimate = rope[rope.count - 2].pos
        let last = rope[rope.count - 1].pos
        context.addQuadCurve(to: last, control: penultimate)
        context.strokePath()
    }

    func drawOnlyHands(in context: CGContext, size: CGSize) {
        context.saveGState()
        context.setStrokeColor(handColor.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch handStyle {
        case .cartoon:
            drawCartoonHand(in: context, size: size, hand: currentData.leftHand)
            drawCartoonHand(in: context, size: size, hand: currentData.rightHand)
        case .wireframe:
            drawWireframeHand(in: context, size: size, hand: currentData.leftHand)
            drawWireframeHand(in: context, size: size, hand: currentData.rightHand)
        }
        context.restoreGState()
    }

    func drawWireframeHand(in context: CGContext, size: CGSize, hand: HandData) {
        guard let wristPos = calculateWristPos(hand: hand, size: size) else { return }

        let (handSize, handScale) = clampedHandSizeScale()

        context.saveGState()
        context.setLineWidth(max(1.6, 3.2 * handSize))
        context.setFillColor(handColor.cgColor)
        drawWobblyCircle(
            in: context,
            center: wristPos,
            radius: max(2.5, 4.7 * handSize),
            onlyFill: true
        )
        context.restoreGState()

        for finger in wireframeFingerJoints {
            context.beginPath()
            var first = true
            for joint in finger {
                guard let point = scaledHandJoint(
                    joint,
                    hand: hand,
                    size: size,
                    wristPos: wristPos,
                    handScale: handScale
                ) else { continue }
                if first {
                    context.move(to: point)
                    first = false
                } else {
                    context.addLine(to: point)
                }
            }
            context.strokePath()
        }
    }

    func drawCartoonHand(in context: CGContext, size: CGSize, hand: HandData) {
        guard let wristPos = calculateWristPos(hand: hand, size: size) else { return }

        // Shrink hand landmarks into a stylized cartoony proportion.
        let (handSize, handScale) = clampedHandSizeScale()

        let knuckles = [HandJoint.indexMCP, .middleMCP, .ringMCP, .littleMCP]
            .compactMap {
                scaledHandJoint($0, hand: hand, size: size, wristPos: wristPos, handScale: handScale)
            }
        let knuckleCenter = averagePoint(knuckles) ?? wristPos
        let palmCenter = interpolate(from: wristPos, to: knuckleCenter, fraction: 0.45)

        let knuckleSpan: CGFloat = if let indexKnuckle = scaledHandJoint(
            .indexMCP,
            hand: hand,
            size: size,
            wristPos: wristPos,
            handScale: handScale
        ), let littleKnuckle = scaledHandJoint(
            .littleMCP,
            hand: hand,
            size: size,
            wristPos: wristPos,
            handScale: handScale
        ) {
            hypot(indexKnuckle.x - littleKnuckle.x, indexKnuckle.y - littleKnuckle.y)
        } else {
            currentFaceRadius * 0.14
        }

        let palmRadius = max(9.0 * handSize, min(22.0 * handSize, knuckleSpan * 0.58))
        let palmVisualScale: CGFloat = 1.35
        let visualPalmRadius = palmRadius * palmVisualScale
        let palmRect = CGRect(
            x: palmCenter.x - visualPalmRadius * 1.25,
            y: palmCenter.y - visualPalmRadius * 0.98,
            width: visualPalmRadius * 2.5,
            height: visualPalmRadius * 1.96
        )
        // Keep finger anchor math on the pre-enlarged palm so visible finger length stays the same.
        let palmAnchorHalfWidth = palmRadius * 1.25
        let palmAnchorHalfHeight = palmRadius * 0.98

        let palmFillColor = darkenedColor(handColor, by: 0.18)

        let wristDx = wristPos.x - palmCenter.x
        let wristDy = wristPos.y - palmCenter.y
        let wristDistance = max(hypot(wristDx, wristDy), 0.001)
        let wristDirX = wristDx / wristDistance
        let wristDirY = wristDy / wristDistance
        let wristAttach = CGPoint(
            x: palmCenter.x + wristDirX * visualPalmRadius * 1.02,
            y: palmCenter.y + wristDirY * visualPalmRadius * 0.82
        )
        context.beginPath()
        context.move(to: wristAttach)
        context.addLine(to: wristPos)
        context.setLineWidth(max(5.0, palmRadius * 0.86))
        context.strokePath()

        context.setFillColor(palmFillColor.cgColor)
        context.fillEllipse(in: palmRect)

        let fingerSpecs: [FingerSpec] = [
            FingerSpec(root: .thumbMP, tip: .thumbTip, width: 0.70, reach: 0.80),
            FingerSpec(root: .indexMCP, tip: .indexTip, width: 0.62, reach: 0.92),
            FingerSpec(root: .middleMCP, tip: .middleTip, width: 0.68, reach: 0.98),
            FingerSpec(root: .ringMCP, tip: .ringTip, width: 0.60, reach: 0.92),
            FingerSpec(root: .littleMCP, tip: .littleTip, width: 0.55, reach: 0.86)
        ]

        for finger in fingerSpecs {
            guard let root = scaledHandJoint(
                finger.root,
                hand: hand,
                size: size,
                wristPos: wristPos,
                handScale: handScale
            ), let rawTip = scaledHandJoint(
                finger.tip,
                hand: hand,
                size: size,
                wristPos: wristPos,
                handScale: handScale
            ) else { continue }

            let rootDx = root.x - palmCenter.x
            let rootDy = root.y - palmCenter.y
            let rootDistance = max(hypot(rootDx, rootDy), 0.001)
            let rootDirX = rootDx / rootDistance
            let rootDirY = rootDy / rootDistance
            let boundaryScale = 1.0 / max(
                0.0001,
                sqrt(
                    (rootDirX * rootDirX) / (palmAnchorHalfWidth * palmAnchorHalfWidth) +
                        (rootDirY * rootDirY) / (palmAnchorHalfHeight * palmAnchorHalfHeight)
                )
            )
            let boundaryPoint = CGPoint(
                x: palmCenter.x + rootDirX * boundaryScale,
                y: palmCenter.y + rootDirY * boundaryScale
            )
            let start = interpolate(from: palmCenter, to: boundaryPoint, fraction: 0.96)
            let tip = interpolate(from: root, to: rawTip, fraction: finger.reach)
            let mid = interpolate(from: start, to: tip, fraction: 0.45)
            let control = interpolate(from: mid, to: root, fraction: 0.75)
            let fingerWidth = max(2.0, palmRadius * finger.width)

            context.beginPath()
            context.move(to: start)
            context.addQuadCurve(to: tip, control: control)
            context.setLineWidth(fingerWidth)
            context.strokePath()

            let tipRadius = fingerWidth * 0.38
            let tipRect = CGRect(
                x: tip.x - tipRadius,
                y: tip.y - tipRadius,
                width: tipRadius * 2,
                height: tipRadius * 2
            )
            context.setFillColor(handColor.cgColor)
            context.fillEllipse(in: tipRect)
            context.setLineWidth(max(1.6, fingerWidth * 0.35))
            context.strokeEllipse(in: tipRect)
        }
    }
}
