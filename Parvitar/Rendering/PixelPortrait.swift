// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

/// Fixed registration for the bundled 58-pixel portrait. Custom sprite folders have no such geometry.
struct PixelPortrait {
    private let head: CGImage
    private let torso: CGImage
    private let restLeft: CGImage
    private let restRight: CGImage
    private let iris: CGImage
    private let fist: CGImage
    private let gestures: [HandGesture: CGImage]

    init?(base: CGImage, hands: CGImage) {
        guard base.width == 58, base.height == 58, hands.width == 96, hands.height == 64,
              let head = base.cropping(to: CGRect(x: 9, y: 3, width: 39, height: 37)),
              let torso = base.cropping(to: CGRect(x: 19, y: 40, width: 19, height: 18)),
              let restLeft = base.cropping(to: CGRect(x: 38, y: 40, width: 8, height: 12)),
              let restRight = base.cropping(to: CGRect(x: 11, y: 40, width: 8, height: 12)),
              let iris = base.cropping(to: CGRect(x: 19, y: 25, width: 5, height: 5)),
              let fist = base.cropping(to: CGRect(x: 12, y: 44, width: 7, height: 8)) else { return nil }
        self.head = head
        self.torso = torso
        self.restLeft = restLeft
        self.restRight = restRight
        self.iris = iris
        self.fist = fist
        let cells: [HandGesture] = [.thumbsUp, .thumbsDown, .peace, .heart, .point, .openPalm]
        var poses: [HandGesture: CGImage] = [:]
        for (index, gesture) in cells.enumerated() {
            let rect = CGRect(x: index % 3 * 32, y: index / 3 * 32, width: 32, height: 32)
            guard let image = hands.cropping(to: rect) else { return nil }
            poses[gesture] = image
        }
        gestures = poses
    }

    func draw(in context: CGContext, pose: PixelPose, data: BlendshapeData, mouthHeight: Float) {
        let leftShoulder = CGPoint(x: 38, y: 44)
        let rightShoulder = CGPoint(x: 19, y: 44)
        let left = handTarget(data.leftHand, bounds: data.faceBounds, shoulder: leftShoulder)
        let right = handTarget(data.rightHand, bounds: data.faceBounds, shoulder: rightShoulder)
        if let left {
            drawSleeve(in: context, from: leftShoulder, to: left)
        } else {
            context.sprite(restLeft, x: 38, y: 40)
        }
        if let right {
            drawSleeve(in: context, from: rightShoulder, to: right)
        } else {
            context.sprite(restRight, x: 11, y: 40)
        }
        context.block(21, 36, 15, 6, 0x380F2E)
        context.block(25, 37, 7, 5, 0xB55846)
        context.sprite(torso, x: 19, y: 40)

        context.saveGState()
        context.translateBy(x: 28.5 + pose.turn * 1.8, y: 37 + pose.nod)
        context.rotate(by: pose.roll)
        context.translateBy(x: -28.5, y: -37)
        context.sprite(head, x: 9, y: 3)
        drawEye(in: context, x: 16, blink: pose.rightBlink, pose: pose)
        drawEye(in: context, x: 31, blink: pose.leftBlink, pose: pose)
        drawMouth(in: context, pose: pose, height: mouthHeight)
        context.restoreGState()

        if let left { drawHand(in: context, at: left, hand: data.leftHand, isLeft: true, data: data) }
        if let right { drawHand(in: context, at: right, hand: data.rightHand, isLeft: false, data: data) }
    }

    private func drawEye(in c: CGContext, x: CGFloat, blink: Float, pose: PixelPose) {
        let skin = 0xFFC785
        let ink = 0x210B10
        if pose.expression != .neutral {
            c.block(x, 19, 10, 4, skin)
            c.block(x, 20, 1, 2, 0xF6996A)
            if pose.expression == .surprised {
                c.block(x + 1, 18, 8, 2, ink)
                c.block(x + 2, 17, 5, 1, 0x5D2C10)
            } else {
                for index in 0 ..< 5 {
                    let step = CGFloat(x == 16 ? index : 4 - index)
                    c.block(x + CGFloat(index * 2), 19 + floor(step * 0.75), 2, 2, ink)
                }
            }
        }

        let gaze = (pose.gaze * 1.4).rounded()
        let vertical = pose.verticalGaze.rounded()
        if blink > 0.58 {
            c.block(x, 23, 10, 8, skin)
            c.block(x + 1, 26, 8, 2, 0xE88963)
            c.block(x, 26, 2, 1, ink)
            c.block(x + 2, 27, 6, 1, ink)
            c.block(x + 8, 26, 2, 1, ink)
        } else {
            if gaze != 0 || vertical != 0 {
                c.block(x + 2, 25, 7, 5, 0xFFF9EE)
                c.sprite(iris, x: x + (x == 16 ? 3 : 2) + gaze, y: 25 + vertical)
            }
            if blink > 0.2 {
                c.block(x, 23, 10, 3, skin)
                c.block(x + 1, 25, 8, 1, 0xCA7055)
                c.block(x, 26, 10, 1, 0x150F2D)
            }
        }
    }

    private func drawMouth(in c: CGContext, pose: PixelPose, height: Float) {
        let offset = CGFloat(max(-0.5, min(0.5, height))) * 2
        guard pose.mouth != .neutral || abs(offset) > 0.25 else { return }
        c.block(25, 35, 7, 3, 0xFFC785)
        let y = 36 - (offset * 2).rounded() / 2
        switch pose.mouth {
        case .open:
            let gap = ceil(pose.opening * 3)
            c.block(25, y - 1, 7, gap, 0x2A0C21)
            c.block(26, y, 5, gap, 0x2A0C21)
            c.block(26, y - 1, 5, 0.7, 0xFFF0D6)
            c.block(27, y + gap - 1, 3, 1, 0xE15252)
        case .smile:
            c.block(24, y - 1, 9, 1, 0x501523)
            c.block(25, y, 7, 1, 0x501523)
            c.block(26, y + 1, 5, 1, 0x501523)
            c.block(26, y, 5, 1, 0xFFF4D9)
        case .sad:
            c.block(25, y + 1, 7, 1, 0x602232)
            c.block(26, y, 5, 1, 0x602232)
            c.block(26, y + 1, 5, 1, 0xFFC785)
        case .neutral:
            c.block(26, y, 5, 1, 0xA85460)
        }
    }

    private func handTarget(_ hand: HandData, bounds: SIMD4<Float>, shoulder: CGPoint) -> CGPoint? {
        guard hand.isDetected, let wrist = hand.joints[.wrist], wrist != .zero else { return nil }
        let centerX = bounds.z > 0 ? bounds.x + bounds.z / 2 : 0.5
        let centerY = bounds.w > 0 ? bounds.y + bounds.w / 2 : 0.5
        let dx = (wrist.x - centerX) / max(0.18, bounds.z)
        let dy = (wrist.y - centerY) / max(0.28, bounds.w)
        let offsetX = 28.5 + CGFloat(dx) * 22 - shoulder.x
        let offsetY = min(51, 36 - CGFloat(dy) * 16) - shoulder.y

        // Reach is measured in portrait pixels, independent of face size and output zoom.
        let reach: CGFloat = 14
        let scale = reach / max(reach, hypot(offsetX, offsetY))
        return CGPoint(x: shoulder.x + (offsetX * scale).rounded(), y: shoulder.y + (offsetY * scale).rounded())
    }

    private func drawSleeve(in c: CGContext, from shoulder: CGPoint, to point: CGPoint) {
        let dx = point.x - shoulder.x
        let dy = point.y - shoulder.y
        let side: CGFloat = shoulder.x > 28.5 ? 1 : -1
        let elbow = CGPoint(
            x: (shoulder.x + dx / 2 + side * min(7, max(0, -dy * 0.4))).rounded(),
            y: min(51, (shoulder.y + dy / 2 + min(7, abs(dx) / 3)).rounded())
        )

        func link(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
            let deltaX = end.x - start.x
            let deltaY = end.y - start.y
            let steps = max(1, Int(max(abs(deltaX), abs(deltaY))))
            return (0 ... steps).map { index in
                let t = CGFloat(index) / CGFloat(steps)
                return CGPoint(x: (start.x + deltaX * t).rounded(), y: (start.y + deltaY * t).rounded())
            }
        }

        let segments = [link(from: shoulder, to: elbow), link(from: elbow, to: point)]
        for segment in segments {
            for p in segment {
                c.block(p.x - 3, p.y - 2, 6, 4, 0x390D2C)
                c.block(p.x - 2, p.y - 3, 4, 6, 0x390D2C)
            }
        }
        for segment in segments {
            for p in segment {
                c.block(p.x - 2, p.y - 2, 4, 4, 0x69042B)
            }
            for p in segment.dropFirst().dropLast() {
                c.block(p.x - (side > 0 ? 2 : 1), p.y - 2, 3, 3, 0xAA102C)
            }
            for p in segment.dropFirst(3).dropLast(3) {
                c.block(p.x - 1 - side, p.y - 2, 2, 2, 0xE62B2C)
            }
        }
    }

    private func drawHand(in c: CGContext, at p: CGPoint, hand: HandData, isLeft: Bool, data: BlendshapeData) {
        let simultaneous = data.leftHand.isDetected && data.rightHand.isDetected
        let active = simultaneous ? hand.gestures : data.gestures
        c.saveGState()
        c.translateBy(x: p.x, y: p.y)
        let gesture = HandGesture.allCases.first(where: active.contains)
        let sideways = gesture == .thumbsUp || gesture == .thumbsDown
        // The camera-facing cells have the thumb on image left. The pinch and resting fist face the opposite way.
        let flip = (gesture == .heart || gesture == nil) ? isLeft : !isLeft
        if flip { c.scaleBy(x: -1, y: 1) }
        if let gesture, let sprite = gestures[gesture] {
            let cuffY: CGFloat = switch gesture {
            case .thumbsUp: 10
            case .thumbsDown: 6
            default: 12
            }
            c.sprite(sprite, x: sideways ? -5 : -8, y: -cuffY, scale: 0.5)
        } else {
            c.sprite(fist, x: -3, y: -4)
        }
        c.restoreGState()
    }
}

private extension CGContext {
    func sprite(_ image: CGImage, x: CGFloat, y: CGFloat, scale: CGFloat = 1) {
        let width = CGFloat(image.width) * scale
        let height = CGFloat(image.height) * scale
        saveGState()
        translateBy(x: x, y: y + height)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        restoreGState()
    }

    func block(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ rgb: Int) {
        setFillColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        fill(CGRect(x: x, y: y, width: width, height: height))
    }
}
