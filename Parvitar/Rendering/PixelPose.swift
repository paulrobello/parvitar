// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

/// Portrait coordinates are in source pixels, with the origin at the upper left.
struct PixelPose {
    var roll: CGFloat = 0
    var turn: CGFloat = 0
    var nod: CGFloat = 0
    var gaze: CGFloat = 0
    var verticalGaze: CGFloat = 0
    var leftBlink: Float = 0
    var rightBlink: Float = 0
    var mouth: PixelManualMouth = .neutral
    var opening: CGFloat = 0
    var expression: PixelManualExpression = .neutral

    @MainActor
    init(renderer: PixelAvatarRenderer, data: BlendshapeData) {
        if renderer.manualOverride {
            let direction: CGFloat = renderer.mirrorMode ? -1 : 1
            switch renderer.manualHeadTilt {
            case .left: roll = -0.19 * direction
            case .right: roll = 0.19 * direction
            case .neutral: break
            }
            switch renderer.manualEyes {
            case .closed: leftBlink = 1
            case .half: leftBlink = 0.45
            case .left: gaze = -1 * direction
            case .right: gaze = direction
            case .neutral: break
            }
            rightBlink = leftBlink
            mouth = renderer.manualMouth
            opening = mouth == .open ? 1 : 0
            expression = renderer.manualExpression
            return
        }

        if data.isFaceDetected {
            let rotation = data.headRotation
            roll = CGFloat(max(-0.26, min(0.26, -rotation.z * renderer.headTiltSensitivity / 4)))
            turn = CGFloat(max(-1, min(1, rotation.y * 2)))
            nod = CGFloat(max(-1, min(1, rotation.x * 2)))
            let horizontal = max(data[.eyeLookOutRight], data[.eyeLookInLeft])
                - max(data[.eyeLookOutLeft], data[.eyeLookInRight])
            let vertical = max(data[.eyeLookDownLeft], data[.eyeLookDownRight])
                - max(data[.eyeLookUpLeft], data[.eyeLookUpRight])
            gaze = CGFloat(max(-1, min(1, horizontal * renderer.eyeGazeSensitivity * 2)))
            verticalGaze = CGFloat(max(-1, min(1, vertical * renderer.eyeGazeSensitivity)))
            let wide = (data[.eyeWideLeft] + data[.eyeWideRight]) / 2
            let down = (data[.browDownLeft] + data[.browDownRight]) / 2
            if wide + data[.browInnerUp] > 0.8 {
                expression = .surprised
            } else if down > 0.5 {
                expression = .angry
            }
        }

        // Audio fallback and automatic blinks remain live without a face observation.
        leftBlink = data[.eyeBlinkLeft] * renderer.eyeBlinkSensitivity
        rightBlink = data[.eyeBlinkRight] * renderer.eyeBlinkSensitivity
        opening = CGFloat(min(1, max(0, data[.jawOpen] * renderer.mouthSensitivity * 2)))
        let gestures = data.gestures
        let smile = (data[.mouthSmileLeft] + data[.mouthSmileRight]) * renderer.mouthSensitivity
        let frown = (data[.mouthFrownLeft] + data[.mouthFrownRight]) * renderer.mouthSensitivity
        if opening > 0.15 {
            mouth = .open
        } else if gestures.contains(.thumbsUp) || gestures.contains(.heart) || smile > 0.35 {
            mouth = .smile
        } else if gestures.contains(.thumbsDown) || frown > 0.35 {
            mouth = .sad
        }
        if gestures.contains(.peace) {
            expression = .surprised
        } else if gestures.contains(.point) {
            expression = .angry
        }
    }
}
