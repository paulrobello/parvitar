// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation

/// RGBA representation used to persist NSColor values in procedural presets.
struct ProceduralPresetColor: Codable, Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(nsColor: NSColor) {
        let resolvedColor = nsColor.usingColorSpace(.sRGB)
            ?? nsColor.usingColorSpace(.deviceRGB)
            ?? NSColor.white
        let red = resolvedColor.redComponent
        let green = resolvedColor.greenComponent
        let blue = resolvedColor.blueComponent
        let alpha = resolvedColor.alphaComponent

        self.red = Double(red)
        self.green = Double(green)
        self.blue = Double(blue)
        self.alpha = Double(alpha)
    }

    var nsColor: NSColor {
        NSColor(
            calibratedRed: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}

/// Accessory visibility toggles included in procedural avatar presets.
struct ProceduralAccessoryPreset: Codable, Equatable, Sendable {
    var showNecktie: Bool
    var showAntennae: Bool
    var showGlasses: Bool
    var showEarrings: Bool
    var showNecklace: Bool
    var showBeanie: Bool
    var showDHHeadphones: Bool
    var showDHHeadphoneMic: Bool
}

/// Full procedural avatar color bundle included in named presets.
struct ProceduralColorSetPreset: Codable, Equatable, Sendable {
    var strokeColor: ProceduralPresetColor
    var handColor: ProceduralPresetColor
    var headFillColor: ProceduralPresetColor
    var eyeBackgroundColor: ProceduralPresetColor
    var eyePupilColor: ProceduralPresetColor
    var eyeStrokeColor: ProceduralPresetColor
    var hairColor: ProceduralPresetColor
    var mouthColor: ProceduralPresetColor
    var mouthFillColor: ProceduralPresetColor
    var necktieColor: ProceduralPresetColor
    var antennaColor: ProceduralPresetColor
    var glassesColor: ProceduralPresetColor
    var glassesFillColor: ProceduralPresetColor
    var earringsColor: ProceduralPresetColor
    var necklaceColor: ProceduralPresetColor
    var beanieColor: ProceduralPresetColor
    var dhHeadphoneColor: ProceduralPresetColor
}

/// Named procedural preset containing style and color packs for one-click recall.
struct ProceduralAvatarPreset: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var hairStyle: ProceduralHairStyle
    var fillSpikeHair: Bool
    var handStyle: ProceduralHandStyle
    var accessories: ProceduralAccessoryPreset
    var colors: ProceduralColorSetPreset
}
