// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation

@MainActor
extension ProceduralAvatarRenderer {
    func drawHair(in context: CGContext, center: CGPoint, radius: CGFloat, style: ProceduralHairStyle, isBack: Bool) {
        context.setStrokeColor(hairColor.cgColor)
        context.setLineWidth(4.0)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Top of head is π/2 in flipped CG context (where Y increases downwards)
        let topAngle = CGFloat.pi / 2.0
        if style != .spikes, !spikeHairSprings.isEmpty {
            spikeHairSprings.removeAll()
        }

        switch style {
        case .none:
            break
        case .messy:
            if !isBack {
                // Front messy hair (top/bangs)
                let startAngle = topAngle - .pi / 2
                let count = 15
                for index in 0 ... count {
                    let angle = startAngle + CGFloat(index) * .pi / CGFloat(count)
                    let r1 = radius
                    let r2: CGFloat = if usesStableDrawingStyle {
                        radius + 10 + (30 * (CGFloat(index) / CGFloat(max(count, 1))))
                    } else {
                        radius + CGFloat.random(in: 10 ... 40)
                    }
                    context.beginPath()
                    context.move(to: CGPoint(x: center.x + r1 * cos(angle), y: center.y + r1 * sin(angle)))
                    context.addLine(to: CGPoint(x: center.x + r2 * cos(angle + 0.05), y: center.y + r2 * sin(angle + 0.05)))
                    context.strokePath()
                }
            }
        case .spikes:
            if !isBack {
                // Springy spikes on top
                let baseSpikeCount = 7
                let sideSpikeCount = 1 // Add one extra spike on each side.
                let spikeCount = baseSpikeCount + (sideSpikeCount * 2)
                let baseArc = 2.0 * .pi / 3.0
                let baseAngleStep = baseArc / CGFloat(baseSpikeCount)
                let startAngle = (topAngle - .pi / 3) - (baseAngleStep * CGFloat(sideSpikeCount))
                let arc = baseArc + (baseAngleStep * CGFloat(sideSpikeCount * 2))
                let angleStep = arc / CGFloat(spikeCount)
                let spikeHeight: CGFloat = 42.0 * 1.2

                if spikeHairSprings.count != spikeCount + 1 {
                    spikeHairSprings.removeAll()
                }

                for index in 0 ... spikeCount {
                    let leftAngle = startAngle + CGFloat(index) * angleStep
                    let rightAngle = leftAngle + angleStep
                    let tipAngle = leftAngle + angleStep / 2

                    let leftBase = CGPoint(
                        x: center.x + radius * cos(leftAngle),
                        y: center.y + radius * sin(leftAngle)
                    )
                    let rightBase = CGPoint(
                        x: center.x + radius * cos(rightAngle),
                        y: center.y + radius * sin(rightAngle)
                    )
                    let restTip = CGPoint(
                        x: center.x + (radius + spikeHeight) * cos(tipAngle),
                        y: center.y + (radius + spikeHeight) * sin(tipAngle)
                    )
                    let tip = updateSpikeHairSpring(index: index, restTip: restTip)

                    if fillSpikeHair {
                        context.beginPath()
                        context.move(to: leftBase)
                        context.addLine(to: tip)
                        context.addLine(to: rightBase)
                        context.closePath()
                        context.saveGState()
                        context.setFillColor(hairColor.withAlphaComponent(0.55).cgColor)
                        context.fillPath()
                        context.restoreGState()
                    }

                    context.beginPath()
                    context.move(to: leftBase)
                    context.addLine(to: tip)
                    context.addLine(to: rightBase)
                    context.strokePath()
                }
            }
        case .bob:
            if isBack {
                // Long back hair (behind the head)
                let hairRadius = radius + 25 // Extend further
                let hairLength: CGFloat = 120 // Longer sides
                let startA = topAngle - .pi * 0.85
                let endA = topAngle + .pi * 0.85

                context.beginPath()
                context.addArc(center: center, radius: hairRadius, startAngle: startA, endAngle: endA, clockwise: false)

                let lp = CGPoint(x: center.x + hairRadius * cos(endA), y: center.y + hairRadius * sin(endA))
                let rp = CGPoint(x: center.x + hairRadius * cos(startA), y: center.y + hairRadius * sin(startA))

                context.addLine(to: CGPoint(x: lp.x, y: lp.y - hairLength))
                context.addLine(to: CGPoint(x: rp.x, y: rp.y - hairLength))
                context.addLine(to: rp)
                context.closePath()

                context.saveGState()
                context.setFillColor(hairColor.cgColor)
                context.fillPath()
                context.restoreGState()

                // Outline
                context.beginPath()
                context.addArc(center: center, radius: hairRadius, startAngle: startA, endAngle: endA, clockwise: false)
                context.addLine(to: CGPoint(x: lp.x, y: lp.y - hairLength))
                context.addLine(to: CGPoint(x: rp.x, y: rp.y - hairLength))
                context.addLine(to: rp)
                context.strokePath()
            } else {
                // Front bangs
                let startAngle = topAngle - .pi / 2.5
                let count = 12
                for index in 0 ... count {
                    let angle = startAngle + CGFloat(index) * (.pi * 0.8) / CGFloat(count)
                    let r1 = radius
                    let r2 = radius + 15
                    context.beginPath()
                    context.move(to: CGPoint(x: center.x + r1 * cos(angle), y: center.y + r1 * sin(angle)))
                    // Curved inwards bangs
                    context.addLine(to: CGPoint(x: center.x + r2 * cos(angle), y: center.y + (r1 - 10) * sin(angle)))
                    context.strokePath()
                }
            }
        case .long:
            if isBack {
                // Long back hair with physics
                if hairRopes.isEmpty || hairRopes.count != 20 {
                    hairRopes = (0 ..< 20).map { _ in [] }
                }

                let startAngle = topAngle - .pi * 0.75
                let endAngle = topAngle + .pi * 0.75
                let count = hairRopes.count

                for index in 0 ..< count {
                    let t = CGFloat(index) / CGFloat(count - 1)
                    let angle = startAngle + t * (endAngle - startAngle)
                    let start = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))

                    updateRopePhysics(
                        rope: &hairRopes[index],
                        start: start,
                        end: nil,
                        config: RopeConfig(
                            segmentCount: 10,
                            gravity: -0.3,
                            targetSegmentDist: 15.0,
                            interactWithHands: true
                        )
                    )

                    strokeSmoothedRope(in: context, rope: hairRopes[index])
                }
            } else {
                // Front bangs for long hair
                let startAngle = topAngle - .pi / 3
                let count = 8
                for index in 0 ... count {
                    let angle = startAngle + CGFloat(index) * (.pi * 0.6) / CGFloat(count)
                    let r1 = radius
                    let r2 = radius + 25
                    context.beginPath()
                    context.move(to: CGPoint(x: center.x + r1 * cos(angle), y: center.y + r1 * sin(angle)))
                    context.addLine(to: CGPoint(x: center.x + r2 * cos(angle + 0.1), y: center.y + (r1 - 20) * sin(angle)))
                    context.strokePath()
                }
            }
        }
    }

    func updateSpikeHairSpring(index: Int, restTip: CGPoint) -> CGPoint {
        while spikeHairSprings.count <= index {
            spikeHairSprings.append(SpikeTipSpring(tip: restTip, velocity: .zero))
        }

        var spring = spikeHairSprings[index]

        // Spring the tip towards its rest position and inject slight head inertia.
        let stiffness: CGFloat = 0.22
        let damping: CGFloat = 0.78
        let inertia: CGFloat = 0.08
        let gravity: CGFloat = -0.08

        let toRestX = restTip.x - spring.tip.x
        let toRestY = restTip.y - spring.tip.y

        spring.velocity.x += toRestX * stiffness + smoothedAccessoryVelocity.x * inertia
        spring.velocity.y += toRestY * stiffness + smoothedAccessoryVelocity.y * inertia + gravity
        spring.velocity.x *= damping
        spring.velocity.y *= damping

        spring.tip.x += spring.velocity.x
        spring.tip.y += spring.velocity.y

        applyHandInteraction(to: &spring.tip)

        let maxStretch: CGFloat = 22.0
        let stretchX = spring.tip.x - restTip.x
        let stretchY = spring.tip.y - restTip.y
        let stretch = sqrt(stretchX * stretchX + stretchY * stretchY)
        if stretch > maxStretch, stretch > 0 {
            let scale = maxStretch / stretch
            spring.tip.x = restTip.x + stretchX * scale
            spring.tip.y = restTip.y + stretchY * scale
            spring.velocity.x *= 0.6
            spring.velocity.y *= 0.6
        }

        spikeHairSprings[index] = spring
        return spring.tip
    }
}
