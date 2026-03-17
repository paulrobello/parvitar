// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import ImageIO

@MainActor
extension ProceduralAvatarRenderer {
    private func drawWobblyPath(
        in context: CGContext,
        segments: Int = 32,
        onlyFill: Bool = false,
        pointAtAngle: (CGFloat) -> CGPoint
    ) {
        context.beginPath()
        for i in 0 ... segments {
            let angle = CGFloat(i) * .pi * 2 / CGFloat(segments)
            let point = pointAtAngle(angle)
            if i == 0 {
                context.move(to: point)
            } else {
                context.addLine(to: point)
            }
        }
        context.closePath()
        if onlyFill {
            context.fillPath()
        } else {
            context.strokePath()
        }
    }

    private func loadCGImage(from url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            return nil
        }
        return image
    }

    func darkenedColor(_ color: NSColor, by amount: CGFloat) -> NSColor {
        guard let rgb = color.usingColorSpace(.deviceRGB) else { return color }
        let factor = max(0.0, min(1.0, 1.0 - amount))
        return NSColor(
            calibratedRed: rgb.redComponent * factor,
            green: rgb.greenComponent * factor,
            blue: rgb.blueComponent * factor,
            alpha: rgb.alphaComponent
        )
    }

    func interpolate(from start: CGPoint, to end: CGPoint, fraction: CGFloat) -> CGPoint {
        CGPoint(
            x: start.x + (end.x - start.x) * fraction,
            y: start.y + (end.y - start.y) * fraction
        )
    }

    func averagePoint(_ points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        let total = points.reduce(CGPoint.zero) { partial, point in
            CGPoint(x: partial.x + point.x, y: partial.y + point.y)
        }
        let divisor = CGFloat(points.count)
        return CGPoint(x: total.x / divisor, y: total.y / divisor)
    }

    var usesStableDrawingStyle: Bool {
        drawingStyle == .stable
    }

    func drawWobblyCircle(in context: CGContext, center: CGPoint, radius: CGFloat, onlyFill: Bool = false) {
        drawWobblyPath(in: context, onlyFill: onlyFill) { angle in
            let wobble: CGFloat = if usesStableDrawingStyle {
                0
            } else {
                CGFloat.random(in: -2 ... 2)
            }
            let r = radius + wobble
            let x = center.x + r * cos(angle)
            let y = center.y + r * sin(angle)
            return CGPoint(x: x, y: y)
        }
    }

    func drawWobblyEllipse(
        in context: CGContext,
        center: CGPoint,
        radiusX: CGFloat,
        radiusY: CGFloat,
        onlyFill: Bool = false
    ) {
        let wobbleScale = min(radiusX, radiusY) / max(max(radiusX, radiusY), 1.0)
        drawWobblyPath(in: context, onlyFill: onlyFill) { angle in
            let wobble: CGFloat = if usesStableDrawingStyle {
                0
            } else {
                CGFloat.random(in: -2 ... 2) * wobbleScale
            }
            let rx = max(0.5, radiusX + wobble)
            let ry = max(0.5, radiusY + wobble)
            let x = center.x + rx * cos(angle)
            let y = center.y + ry * sin(angle)
            return CGPoint(x: x, y: y)
        }
    }

    func drawWobblyEye(
        in context: CGContext,
        center: CGPoint,
        radius: CGFloat,
        openness: CGFloat,
        gaze: CGPoint
    ) {
        let eyeStrokeThickness = max(0.4, min(4.0, eyeStrokeThicknessMultiplier))
        let clampedOpenness = max(0.0, min(1.0, openness))
        context.setStrokeColor(eyeStrokeColor.cgColor)
        context.setLineWidth(3.0 * eyeStrokeThickness)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if clampedOpenness < 0.08 {
            // Closed eye (arc)
            context.beginPath()
            let w = radius * 1.2
            context.move(to: CGPoint(x: center.x - w, y: center.y))
            // Quad curve control point adjusted for flipped Y
            context.addQuadCurve(to: CGPoint(x: center.x + w, y: center.y), control: CGPoint(x: center.x, y: center.y + 5))
            context.strokePath()
        } else {
            // Eye openness is represented by vertical squashing.
            let verticalRadius = max(radius * 0.12, radius * clampedOpenness)
            if eyeBackgroundColor != .clear {
                context.setFillColor(eyeBackgroundColor.cgColor)
                drawWobblyEllipse(
                    in: context,
                    center: center,
                    radiusX: radius,
                    radiusY: verticalRadius,
                    onlyFill: true
                )
            }
            drawWobblyEllipse(in: context, center: center, radiusX: radius, radiusY: verticalRadius)

            let minDim = CGFloat(min(outputSize.width, outputSize.height))
            let basePupilSize: CGFloat = 4 * (radius / (minDim * 0.35 * 0.08))
            let pupilSize = basePupilSize * pupilSizeMultiplier

            let maxX = max(0, radius - pupilSize / 2)
            let maxY = max(0, verticalRadius - pupilSize / 2)
            guard maxX > 0.01, maxY > 0.01 else { return }

            // Pupil with tracking, constrained to the visible elliptical eye area.
            var gazeX = gaze.x * maxX * 0.9
            var gazeY = gaze.y * maxY * 0.9
            let normalizedDistance = (gazeX * gazeX) / (maxX * maxX) + (gazeY * gazeY) / (maxY * maxY)
            if normalizedDistance > 1.0 {
                let scale = 1.0 / sqrt(normalizedDistance)
                gazeX *= scale
                gazeY *= scale
            }

            context.setFillColor(eyePupilColor.cgColor)
            let pupilRect = CGRect(
                x: center.x + gazeX - pupilSize / 2,
                y: center.y + gazeY - pupilSize / 2,
                width: pupilSize,
                height: pupilSize
            )
            context.fillEllipse(in: pupilRect)
        }
    }

    func drawGlasses(
        in context: CGContext,
        leftEye: CGPoint,
        rightEye: CGPoint,
        eyeRadius: CGFloat,
        featureOffset: CGPoint
    ) {
        let frameRadius = eyeRadius * 1.35
        let bridgeY = (leftEye.y + rightEye.y) * 0.5
        let bridgeInset = frameRadius * 0.8
        // Eye placement in this style uses eyeSpacing = faceRadius * 0.4.
        let inferredFaceRadius = max(1.0, abs(leftEye.x - featureOffset.x) / 0.4)

        context.saveGState()
        context.setStrokeColor(glassesColor.cgColor)
        context.setFillColor(glassesFillColor.cgColor)
        context.setLineWidth(3.0)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if glassesFillColor != .clear {
            context.fillEllipse(in: CGRect(
                x: leftEye.x - frameRadius,
                y: leftEye.y - frameRadius,
                width: frameRadius * 2,
                height: frameRadius * 2
            ))
            context.fillEllipse(in: CGRect(
                x: rightEye.x - frameRadius,
                y: rightEye.y - frameRadius,
                width: frameRadius * 2,
                height: frameRadius * 2
            ))
        }

        // Left frame
        drawWobblyCircle(in: context, center: leftEye, radius: frameRadius)

        // Right frame
        drawWobblyCircle(in: context, center: rightEye, radius: frameRadius)

        // Bridge
        context.beginPath()
        context.move(to: CGPoint(x: leftEye.x + bridgeInset, y: bridgeY))
        context.addLine(to: CGPoint(x: rightEye.x - bridgeInset, y: bridgeY))
        context.strokePath()

        // Temple arms from frames to side of head.
        let leftTempleStart = CGPoint(x: leftEye.x - frameRadius, y: leftEye.y)
        let rightTempleStart = CGPoint(x: rightEye.x + frameRadius, y: rightEye.y)
        let leftTempleEnd = CGPoint(
            x: -inferredFaceRadius * 1.03 + featureOffset.x * 0.45,
            y: leftEye.y - frameRadius * 0.08
        )
        let rightTempleEnd = CGPoint(
            x: inferredFaceRadius * 1.03 + featureOffset.x * 0.45,
            y: rightEye.y - frameRadius * 0.08
        )

        context.beginPath()
        context.move(to: leftTempleStart)
        context.addLine(to: leftTempleEnd)
        context.move(to: rightTempleStart)
        context.addLine(to: rightTempleEnd)
        context.strokePath()

        context.restoreGState()
    }

    func drawBeanie(in context: CGContext, faceRadius: CGFloat, _ featureOffset: CGPoint, velocity: CGPoint) {
        context.saveGState()

        let swayX = velocity.x * 0.25
        let swayY = velocity.y * 0.08
        // Keep beanie anchored to skull: facial feature offsets are pseudo-3D and can
        // move significantly during yaw/pitch, so we only apply a small clamped amount.
        let clampedFeatureX = max(-faceRadius * 0.06, min(faceRadius * 0.06, featureOffset.x * 0.12))
        let clampedFeatureY = max(-faceRadius * 0.04, min(faceRadius * 0.04, -featureOffset.y * 0.10))
        let brimCenter = CGPoint(
            x: clampedFeatureX + swayX,
            y: faceRadius * 0.32 + clampedFeatureY + swayY
        )
        let hatWidth = faceRadius * 1.95
        let hatHeight = faceRadius * 0.92
        let brimHeight = faceRadius * 0.22
        let domeBaseY = brimCenter.y + brimHeight * 0.45

        context.setLineWidth(3.0)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(beanieColor.cgColor)
        context.setFillColor(darkenedColor(beanieColor, by: 0.08).cgColor)

        let leftBase = CGPoint(x: brimCenter.x - hatWidth * 0.5, y: domeBaseY)
        let rightBase = CGPoint(x: brimCenter.x + hatWidth * 0.5, y: domeBaseY)
        let top = CGPoint(x: brimCenter.x, y: domeBaseY + hatHeight)
        let leftControl = CGPoint(x: brimCenter.x - hatWidth * 0.42, y: domeBaseY + hatHeight * 0.72)
        let rightControl = CGPoint(x: brimCenter.x + hatWidth * 0.42, y: domeBaseY + hatHeight * 0.72)

        context.beginPath()
        context.move(to: leftBase)
        context.addQuadCurve(to: top, control: leftControl)
        context.addQuadCurve(to: rightBase, control: rightControl)
        context.closePath()
        context.drawPath(using: .fillStroke)

        let brimRect = CGRect(
            x: brimCenter.x - hatWidth * 0.53,
            y: brimCenter.y - brimHeight * 0.5,
            width: hatWidth * 1.06,
            height: brimHeight
        )
        let brimPath = CGPath(
            roundedRect: brimRect,
            cornerWidth: brimHeight * 0.45,
            cornerHeight: brimHeight * 0.45,
            transform: nil
        )
        context.setFillColor(darkenedColor(beanieColor, by: 0.25).cgColor)
        context.addPath(brimPath)
        context.fillPath()
        context.setStrokeColor(beanieColor.cgColor)
        context.addPath(brimPath)
        context.strokePath()

        context.setStrokeColor(darkenedColor(beanieColor, by: 0.35).cgColor)
        context.setLineWidth(1.5)
        let ribCount = 11
        context.saveGState()
        context.addPath(brimPath)
        context.clip()
        for index in 0 ... ribCount {
            let t = CGFloat(index) / CGFloat(ribCount)
            let ribX = brimRect.minX + brimRect.width * t
            context.beginPath()
            context.move(to: CGPoint(x: ribX, y: brimRect.minY))
            context.addLine(to: CGPoint(x: ribX, y: brimRect.maxY))
            context.strokePath()
        }
        context.restoreGState()

        let pomPomRadius = faceRadius * 0.11
        let pomPomCenter = CGPoint(x: top.x + swayX * 0.2, y: top.y + pomPomRadius * 0.68)
        let pomPomRect = CGRect(
            x: pomPomCenter.x - pomPomRadius,
            y: pomPomCenter.y - pomPomRadius,
            width: pomPomRadius * 2,
            height: pomPomRadius * 2
        )
        context.setFillColor(beanieColor.cgColor)
        context.fillEllipse(in: pomPomRect)
        context.setStrokeColor(darkenedColor(beanieColor, by: 0.30).cgColor)
        context.setLineWidth(2.0)
        context.strokeEllipse(in: pomPomRect)

        context.restoreGState()
    }

    func drawDHHeadphones(in context: CGContext, faceRadius: CGFloat, _ featureOffset: CGPoint, velocity: CGPoint) {
        context.saveGState()

        let clampedFeatureX = max(-faceRadius * 0.08, min(faceRadius * 0.08, featureOffset.x * 0.22))
        let clampedFeatureY = max(-faceRadius * 0.03, min(faceRadius * 0.03, -featureOffset.y * 0.06))
        let swayX = velocity.x * 0.28
        let swayY = velocity.y * 0.06
        let verticalDrop = -faceRadius * 0.06

        let centerX = clampedFeatureX + swayX
        let centerY = clampedFeatureY + swayY + verticalDrop
        let earHeightOffset = faceRadius * 0.02
        let headphoneWidthScale: CGFloat = 1.10

        let cupWidth = faceRadius * 0.34 * headphoneWidthScale
        let cupHeight = faceRadius * 0.62
        let cupCorner = cupWidth * 0.28
        let leftCupCenter = CGPoint(
            x: centerX - faceRadius * 0.98 * headphoneWidthScale,
            y: centerY + earHeightOffset
        )
        let rightCupCenter = CGPoint(
            x: centerX + faceRadius * 0.98 * headphoneWidthScale,
            y: centerY + earHeightOffset
        )

        // Draw the band as a skull-centered arc so it matches the head contour.
        let bandRadius = faceRadius * 1.03 * headphoneWidthScale
        let bandStartAngle = CGFloat.pi * 0.90 // ~162 degrees
        let bandEndAngle = CGFloat.pi * 0.10 // ~18 degrees
        let bandCenter = CGPoint(x: centerX, y: centerY - faceRadius * 0.035)

        let outerBandWidth = faceRadius * 0.20
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(outerBandWidth)
        context.setStrokeColor(darkenedColor(dhHeadphoneColor, by: 0.32).cgColor)
        context.beginPath()
        context.addArc(
            center: bandCenter,
            radius: bandRadius,
            startAngle: bandStartAngle,
            endAngle: bandEndAngle,
            clockwise: true
        )
        context.strokePath()

        context.setLineWidth(faceRadius * 0.11)
        context.setStrokeColor(dhHeadphoneColor.cgColor)
        context.beginPath()
        context.addArc(
            center: bandCenter,
            radius: bandRadius,
            startAngle: bandStartAngle,
            endAngle: bandEndAngle,
            clockwise: true
        )
        context.strokePath()

        func drawCup(center: CGPoint) {
            let cupRect = CGRect(
                x: center.x - cupWidth * 0.5,
                y: center.y - cupHeight * 0.5,
                width: cupWidth,
                height: cupHeight
            )
            let cupPath = CGPath(
                roundedRect: cupRect,
                cornerWidth: cupCorner,
                cornerHeight: cupCorner,
                transform: nil
            )

            context.setFillColor(darkenedColor(dhHeadphoneColor, by: 0.14).cgColor)
            context.addPath(cupPath)
            context.fillPath()

            context.setStrokeColor(dhHeadphoneColor.cgColor)
            context.setLineWidth(2.5)
            context.addPath(cupPath)
            context.strokePath()

            let cushionInsetX = cupWidth * 0.18
            let cushionInsetY = cupHeight * 0.16
            let cushionRect = cupRect.insetBy(dx: cushionInsetX, dy: cushionInsetY)
            let cushionPath = CGPath(
                roundedRect: cushionRect,
                cornerWidth: cupCorner * 0.7,
                cornerHeight: cupCorner * 0.7,
                transform: nil
            )
            context.setFillColor(darkenedColor(dhHeadphoneColor, by: 0.35).cgColor)
            context.addPath(cushionPath)
            context.fillPath()
        }

        drawCup(center: leftCupCenter)
        drawCup(center: rightCupCenter)

        if showDHHeadphoneMicrophone {
            let boomStart = CGPoint(
                x: rightCupCenter.x - cupWidth * 0.20,
                y: rightCupCenter.y - cupHeight * 0.26
            )
            let boomTip = CGPoint(
                x: centerX + faceRadius * 0.42,
                y: centerY - faceRadius * 0.34
            )
            let boomControl = CGPoint(
                x: centerX + faceRadius * 0.78,
                y: centerY - faceRadius * 0.16
            )

            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(faceRadius * 0.06)
            context.setStrokeColor(darkenedColor(dhHeadphoneColor, by: 0.35).cgColor)
            context.beginPath()
            context.move(to: boomStart)
            context.addQuadCurve(to: boomTip, control: boomControl)
            context.strokePath()

            context.setLineWidth(faceRadius * 0.035)
            context.setStrokeColor(darkenedColor(dhHeadphoneColor, by: 0.10).cgColor)
            context.beginPath()
            context.move(to: boomStart)
            context.addQuadCurve(to: boomTip, control: boomControl)
            context.strokePath()

            let micTipRadius = faceRadius * 0.09
            let micTipRect = CGRect(
                x: boomTip.x - micTipRadius,
                y: boomTip.y - micTipRadius,
                width: micTipRadius * 2,
                height: micTipRadius * 2
            )
            context.setFillColor(darkenedColor(dhHeadphoneColor, by: 0.28).cgColor)
            context.fillEllipse(in: micTipRect)
            context.setStrokeColor(darkenedColor(dhHeadphoneColor, by: 0.45).cgColor)
            context.setLineWidth(1.8)
            context.strokeEllipse(in: micTipRect)
        }

        context.restoreGState()
    }

    func drawWobblyMouth(in context: CGContext, center: CGPoint, width: CGFloat, open: CGFloat, smile: CGFloat) {
        context.setStrokeColor(mouthColor.cgColor)
        context.beginPath()

        let h = (smile * 20) - (open * 40)
        let left = CGPoint(x: center.x - width / 2, y: center.y)
        let right = CGPoint(x: center.x + width / 2, y: center.y)
        let ctrl = CGPoint(x: center.x, y: center.y - 20 - h)

        context.move(to: left)
        context.addQuadCurve(to: right, control: ctrl)

        if open > 0.1 {
            let bottomCtrl = CGPoint(x: center.x, y: center.y - 20 - h - (open * 60))
            context.addQuadCurve(to: left, control: bottomCtrl)

            if mouthFillColor != .clear {
                context.saveGState()
                context.setFillColor(mouthFillColor.cgColor)
                context.fillPath()
                context.restoreGState()

                // Redraw the path for the stroke
                context.beginPath()
                context.move(to: left)
                context.addQuadCurve(to: right, control: ctrl)
                context.addQuadCurve(to: left, control: bottomCtrl)
            }
        }

        context.strokePath()
    }

    func updateBackground() {
        if backgroundImageURL != nil {
            loadBackgroundImage()
        }
    }

    func drawBackground(in context: CGContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)

        switch backgroundMode {
        case .solidColor:
            context.setFillColor(backgroundColor.cgColor)
            context.fill(rect)
        case .greenScreen:
            context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
            context.fill(rect)
        case .customImage:
            if let bgImage = backgroundCGImage {
                context.draw(bgImage, in: rect)
            } else {
                context.setFillColor(backgroundColor.cgColor)
                context.fill(rect)
            }
        case .transparent:
            context.clear(rect)
        }
    }

    func loadBackgroundImage() {
        guard let url = backgroundImageURL else {
            backgroundCGImage = nil
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        backgroundCGImage = loadCGImage(from: url)
    }
}
