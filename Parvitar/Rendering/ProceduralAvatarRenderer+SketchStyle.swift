// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation

@MainActor
extension ProceduralAvatarRenderer {
    func drawSketchHappy(in context: CGContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let faceRadius = min(size.width, size.height) * 0.35
        currentFaceRadius = faceRadius

        // Extract tracking data
        let roll = CGFloat(currentData.headRotation.z)
        let pitch = CGFloat(currentData.headRotation.x)
        let yaw = CGFloat(currentData.headRotation.y)
        let translation = currentData.headTranslation

        let mouthOpen = CGFloat(currentData[.jawOpen]) * expressionSensitivity
        let smileLeft = CGFloat(currentData[.mouthSmileLeft]) * expressionSensitivity
        let smileRight = CGFloat(currentData[.mouthSmileRight]) * expressionSensitivity
        let eyeBlinkLeft = CGFloat(currentData[.eyeBlinkLeft])
        let eyeBlinkRight = CGFloat(currentData[.eyeBlinkRight])

        let gestures = currentData.gestures
        let gestureSmileBoost: CGFloat = gestures.contains(.thumbsUp) ? 0.8 : 0.0
        let gestureSurpriseBoost: CGFloat = gestures.contains(.peace) ? 0.45 : 0.0
        let gestureFrownBoost: CGFloat = gestures.contains(.point) ? 0.25 : 0.0
        let gestureBlinkFloor: CGFloat = gestures.contains(.openPalm) ? 0.35 : 0.0

        context.saveGState()

        // Apply head rotation (roll) and camera transforms
        var translationX = CGFloat(translation.x) * size.width * 0.24
        if mirrorMode {
            translationX = -translationX
        }
        let translationY = CGFloat(translation.y) * size.height * 0.18
        let depthScale = max(0.82, min(1.2, 1.0 - CGFloat(translation.z) * 0.28))

        context.translateBy(
            x: center.x + translationX,
            y: center.y + cameraHeightOffset * size.height + translationY
        )
        context.scaleBy(x: cameraZoom * depthScale, y: cameraZoom * depthScale)
        context.rotate(by: roll)

        // Apply head pitch/yaw (simulated by offsetting features)
        let featureOffset = CGPoint(x: yaw * faceRadius * 0.5, y: -pitch * faceRadius * 0.5)
        var featureVelocity = CGPoint.zero
        if let lastFeatureOffset {
            featureVelocity = CGPoint(
                x: featureOffset.x - lastFeatureOffset.x,
                y: featureOffset.y - lastFeatureOffset.y
            )
        }
        lastFeatureOffset = featureOffset

        var headVelocity = CGPoint.zero
        if let lastHeadRotation {
            let deltaPitch = pitch - lastHeadRotation.pitch
            let deltaYaw = yaw - lastHeadRotation.yaw
            let deltaRoll = roll - lastHeadRotation.roll
            headVelocity = CGPoint(
                x: (deltaYaw * faceRadius * 3.0) + (deltaRoll * faceRadius * 2.0),
                y: -deltaPitch * faceRadius * 3.0
            )
        }
        lastHeadRotation = HeadRotationSnapshot(pitch: pitch, yaw: yaw, roll: roll)

        // Blend head-derived inertial motion with a small amount of feature offset velocity.
        // Keep this heavily damped to avoid perpetual "windmill" motion.
        let rawAccessoryVelocity = CGPoint(
            x: headVelocity.x + (featureVelocity.x * 0.1),
            y: headVelocity.y + (featureVelocity.y * 0.1)
        )
        let clampedAccessoryVelocity = CGPoint(
            x: max(-5.0, min(5.0, rawAccessoryVelocity.x)),
            y: max(-5.0, min(5.0, rawAccessoryVelocity.y))
        )
        smoothedAccessoryVelocity = CGPoint(
            x: smoothedAccessoryVelocity.x * 0.9 + clampedAccessoryVelocity.x * 0.1,
            y: smoothedAccessoryVelocity.y * 0.9 + clampedAccessoryVelocity.y * 0.1
        )
        let accessoryVelocity = smoothedAccessoryVelocity

        // 1. Draw Arms (Connecting from head to wrist) - Arms drawn first to be behind everything
        // Note: Arms connect to the head circle (skull), so we ignore face featureOffset for the head-side anchor.
        drawArms(in: context, size: size, faceRadius: faceRadius, featureOffset: .zero)

        let shouldDrawHair = !showBeanie

        // 2. Draw Hair (Back)
        if shouldDrawHair {
            drawHair(in: context, center: .zero, radius: faceRadius, style: hairStyle, isBack: true)
        }

        // 3. Draw Face Circle (Head) - With optional fill
        context.setStrokeColor(color.cgColor)
        let headLineThickness = max(0.4, min(4.0, headLineThicknessMultiplier))
        context.setLineWidth(4.0 * headLineThickness)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if headFillColor != .clear {
            context.saveGState()
            context.setFillColor(headFillColor.cgColor)
            // Use a slightly larger radius for fill to cover arm connections
            drawWobblyCircle(in: context, center: .zero, radius: faceRadius, onlyFill: true)
            context.restoreGState()
        }
        drawWobblyCircle(in: context, center: .zero, radius: faceRadius)

        // 4. Draw Hair (Front)
        if shouldDrawHair {
            drawHair(in: context, center: .zero, radius: faceRadius, style: hairStyle, isBack: false)
        }

        // 5. Draw beanie after hair so it sits on top of strands/spikes.
        let beanieVelocity = CGPoint(x: accessoryVelocity.x * 0.08, y: accessoryVelocity.y * 0.06)
        if showBeanie {
            drawBeanie(in: context, faceRadius: faceRadius, featureOffset, velocity: beanieVelocity)
        }

        // 6. Draw Accessories
        let necktieVelocity = CGPoint(x: accessoryVelocity.x * 0.1, y: accessoryVelocity.y * 0.12)
        let antennaVelocity = CGPoint(x: accessoryVelocity.x * 0.2, y: accessoryVelocity.y * 0.2)
        let necklaceVelocity = CGPoint(x: accessoryVelocity.x * 0.09, y: accessoryVelocity.y * 0.11)
        let dhHeadphoneVelocity = CGPoint(x: accessoryVelocity.x * 0.08, y: accessoryVelocity.y * 0.05)
        if showNecktie {
            drawNecktie(in: context, faceRadius: faceRadius, featureOffset, velocity: necktieVelocity)
        }
        if showAntennae {
            drawAntennae(in: context, faceRadius: faceRadius, featureOffset, velocity: antennaVelocity)
        }
        if showEarrings {
            drawEarrings(in: context, faceRadius: faceRadius, featureOffset, velocity: necktieVelocity)
        }
        if showNecklace {
            drawNecklace(in: context, faceRadius: faceRadius, featureOffset, velocity: necklaceVelocity)
        }
        if showDHHeadphones {
            drawDHHeadphones(in: context, faceRadius: faceRadius, featureOffset, velocity: dhHeadphoneVelocity)
        }

        // 7. Draw Mouth
        // mouthHeightOffset: -0.1 means 10% lower (radius * 0.1)
        let mouthY = -faceRadius * (0.4 - mouthHeightOffset) + featureOffset.y
        let mouthWidth = faceRadius * 0.4 * mouthWidthMultiplier
        drawWobblyMouth(
            in: context,
            center: CGPoint(x: featureOffset.x, y: mouthY),
            width: mouthWidth,
            open: (mouthOpen + gestureSurpriseBoost) * mouthSizeMultiplier,
            smile: max(-1.0, min(1.0, (smileLeft + smileRight) / 2 + gestureSmileBoost - gestureFrownBoost))
        )

        // 8. Draw Eyes
        let eyeSpacing = faceRadius * 0.4
        let eyeY = faceRadius * 0.1
        let eyeRadius = faceRadius * 0.08 * eyeSizeMultiplier
        let leftBlink = max(eyeBlinkLeft, gestureBlinkFloor)
        let rightBlink = max(eyeBlinkRight, gestureBlinkFloor)
        let leftOpenness = Self.eyeOpenness(fromBlink: leftBlink, useBinaryEyeState: useBinaryEyeState)
        let rightOpenness = Self.eyeOpenness(fromBlink: rightBlink, useBinaryEyeState: useBinaryEyeState)
        let smoothedGaze = currentSmoothedPupilGaze()

        // Left Eye
        let leftEyePos = CGPoint(x: -eyeSpacing + featureOffset.x, y: eyeY + featureOffset.y)
        drawWobblyEye(
            in: context,
            center: leftEyePos,
            radius: eyeRadius,
            openness: leftOpenness,
            gaze: smoothedGaze
        )

        // Right Eye
        let rightEyePos = CGPoint(x: eyeSpacing + featureOffset.x, y: eyeY + featureOffset.y)
        drawWobblyEye(
            in: context,
            center: rightEyePos,
            radius: eyeRadius,
            openness: rightOpenness,
            gaze: smoothedGaze
        )

        // Optional glasses overlay
        if showGlasses {
            drawGlasses(
                in: context,
                leftEye: leftEyePos,
                rightEye: rightEyePos,
                eyeRadius: eyeRadius,
                featureOffset: featureOffset
            )
        }

        // 9. Draw Hands (at the end of arms)
        drawOnlyHands(in: context, size: size)

        context.restoreGState()
    }

    func currentSmoothedPupilGaze() -> CGPoint {
        let lookInL = currentData[.eyeLookInLeft]
        let lookOutL = currentData[.eyeLookOutLeft]
        let lookOutR = currentData[.eyeLookOutRight]
        let lookInR = currentData[.eyeLookInRight]
        let lookUpL = currentData[.eyeLookUpLeft]
        let lookUpR = currentData[.eyeLookUpRight]
        let lookDownL = currentData[.eyeLookDownLeft]
        let lookDownR = currentData[.eyeLookDownRight]

        let rawX = CGFloat(lookInL - lookOutL + lookOutR - lookInR)
        let rawY = CGFloat(lookUpL + lookUpR - lookDownL - lookDownR)

        let deadband = max(0.0, min(0.3, pupilGazeDeadband))
        let smoothing = max(0.0, min(0.97, pupilGazeSmoothing))

        let inputX: CGFloat = abs(rawX) < deadband ? 0 : rawX
        let inputY: CGFloat = abs(rawY) < deadband ? 0 : rawY

        smoothedPupilGaze = CGPoint(
            x: smoothedPupilGaze.x * smoothing + inputX * (1.0 - smoothing),
            y: smoothedPupilGaze.y * smoothing + inputY * (1.0 - smoothing)
        )

        return CGPoint(
            x: max(-1.0, min(1.0, smoothedPupilGaze.x)),
            y: max(-1.0, min(1.0, smoothedPupilGaze.y))
        )
    }
}
