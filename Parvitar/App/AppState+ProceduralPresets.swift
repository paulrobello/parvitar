// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation

extension AppState {
    /// Returns the saved procedural preset matching the given ID.
    func proceduralAvatarPreset(id: UUID?) -> ProceduralAvatarPreset? {
        guard let id else { return nil }
        return proceduralAvatarPresets.first { $0.id == id }
    }

    /// Captures current procedural avatar settings into a named preset.
    @discardableResult
    func saveProceduralAvatarPreset(named rawName: String) -> ProceduralAvatarPreset? {
        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }

        let existing = proceduralAvatarPresets.first {
            $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        }

        let preset = ProceduralAvatarPreset(
            id: existing?.id ?? UUID(),
            name: trimmedName,
            hairStyle: proceduralHairStyle,
            fillSpikeHair: proceduralFillSpikeHair,
            handStyle: proceduralHandStyle,
            accessories: ProceduralAccessoryPreset(
                showNecktie: proceduralShowNecktie,
                showAntennae: proceduralShowAntennae,
                showGlasses: proceduralShowGlasses,
                showEarrings: proceduralShowEarrings,
                showNecklace: proceduralShowNecklace,
                showBeanie: proceduralShowBeanie,
                showDHHeadphones: proceduralShowDHHeadphones,
                showDHHeadphoneMic: proceduralShowDHHeadphoneMic
            ),
            colors: ProceduralColorSetPreset(
                strokeColor: ProceduralPresetColor(nsColor: proceduralColor),
                handColor: ProceduralPresetColor(nsColor: proceduralHandColor),
                headFillColor: ProceduralPresetColor(nsColor: proceduralHeadFillColor),
                eyeBackgroundColor: ProceduralPresetColor(nsColor: proceduralEyeBackgroundColor),
                eyePupilColor: ProceduralPresetColor(nsColor: proceduralEyePupilColor),
                eyeStrokeColor: ProceduralPresetColor(nsColor: proceduralEyeStrokeColor),
                hairColor: ProceduralPresetColor(nsColor: proceduralHairColor),
                mouthColor: ProceduralPresetColor(nsColor: proceduralMouthColor),
                mouthFillColor: ProceduralPresetColor(nsColor: proceduralMouthFillColor),
                necktieColor: ProceduralPresetColor(nsColor: proceduralNecktieColor),
                antennaColor: ProceduralPresetColor(nsColor: proceduralAntennaColor),
                glassesColor: ProceduralPresetColor(nsColor: proceduralGlassesColor),
                glassesFillColor: ProceduralPresetColor(nsColor: proceduralGlassesFillColor),
                earringsColor: ProceduralPresetColor(nsColor: proceduralEarringsColor),
                necklaceColor: ProceduralPresetColor(nsColor: proceduralNecklaceColor),
                beanieColor: ProceduralPresetColor(nsColor: proceduralBeanieColor),
                dhHeadphoneColor: ProceduralPresetColor(nsColor: proceduralDHHeadphoneColor)
            )
        )

        if let index = existing.flatMap({ existingPreset in
            proceduralAvatarPresets.firstIndex { $0.id == existingPreset.id }
        }) {
            proceduralAvatarPresets[index] = preset
        } else {
            proceduralAvatarPresets.append(preset)
            proceduralAvatarPresets.sort {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }

        return preset
    }

    /// Applies a saved procedural avatar preset to active procedural settings.
    func applyProceduralAvatarPreset(_ preset: ProceduralAvatarPreset) {
        proceduralHairStyle = preset.hairStyle
        proceduralFillSpikeHair = preset.fillSpikeHair
        proceduralHandStyle = preset.handStyle
        proceduralShowNecktie = preset.accessories.showNecktie
        proceduralShowAntennae = preset.accessories.showAntennae
        proceduralShowGlasses = preset.accessories.showGlasses
        proceduralShowEarrings = preset.accessories.showEarrings
        proceduralShowNecklace = preset.accessories.showNecklace
        proceduralShowBeanie = preset.accessories.showBeanie
        proceduralShowDHHeadphones = preset.accessories.showDHHeadphones
        proceduralShowDHHeadphoneMic = preset.accessories.showDHHeadphoneMic

        proceduralColor = preset.colors.strokeColor.nsColor
        proceduralHandColor = preset.colors.handColor.nsColor
        proceduralHeadFillColor = preset.colors.headFillColor.nsColor
        proceduralEyeBackgroundColor = preset.colors.eyeBackgroundColor.nsColor
        proceduralEyePupilColor = preset.colors.eyePupilColor.nsColor
        proceduralEyeStrokeColor = preset.colors.eyeStrokeColor.nsColor
        proceduralHairColor = preset.colors.hairColor.nsColor
        proceduralMouthColor = preset.colors.mouthColor.nsColor
        proceduralMouthFillColor = preset.colors.mouthFillColor.nsColor
        proceduralNecktieColor = preset.colors.necktieColor.nsColor
        proceduralAntennaColor = preset.colors.antennaColor.nsColor
        proceduralGlassesColor = preset.colors.glassesColor.nsColor
        proceduralGlassesFillColor = preset.colors.glassesFillColor.nsColor
        proceduralEarringsColor = preset.colors.earringsColor.nsColor
        proceduralNecklaceColor = preset.colors.necklaceColor.nsColor
        proceduralBeanieColor = preset.colors.beanieColor.nsColor
        proceduralDHHeadphoneColor = preset.colors.dhHeadphoneColor.nsColor
    }

    /// Removes a saved procedural avatar preset.
    func deleteProceduralAvatarPreset(id: UUID) {
        proceduralAvatarPresets.removeAll { $0.id == id }
    }

    /// Renames a saved procedural avatar preset while preserving its ID and settings.
    @discardableResult
    func renameProceduralAvatarPreset(id: UUID, to rawName: String) -> ProceduralAvatarPreset? {
        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, let index = proceduralAvatarPresets.firstIndex(where: { $0.id == id }) else { return nil }

        let hasConflict = proceduralAvatarPresets.contains {
            $0.id != id && $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        }
        guard !hasConflict else { return nil }

        proceduralAvatarPresets[index].name = trimmedName
        proceduralAvatarPresets.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return proceduralAvatarPresets.first { $0.id == id }
    }

    /// Duplicates a saved procedural avatar preset with a new ID and unique name.
    @discardableResult
    func duplicateProceduralAvatarPreset(id: UUID, named rawName: String?) -> ProceduralAvatarPreset? {
        guard let source = proceduralAvatarPresets.first(where: { $0.id == id }) else { return nil }

        let preferredName = rawName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName: String = if let preferredName, !preferredName.isEmpty {
            preferredName
        } else {
            "\(source.name) Copy"
        }

        var duplicate = source
        duplicate.id = UUID()
        duplicate.name = uniqueProceduralPresetName(from: baseName)
        proceduralAvatarPresets.append(duplicate)
        proceduralAvatarPresets.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return duplicate
    }

    private func uniqueProceduralPresetName(from baseName: String) -> String {
        let normalizedBase = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBase.isEmpty else { return "Preset" }

        let nameSet = Set(proceduralAvatarPresets.map { $0.name.lowercased() })
        if !nameSet.contains(normalizedBase.lowercased()) {
            return normalizedBase
        }

        var index = 2
        while true {
            let candidate = "\(normalizedBase) \(index)"
            if !nameSet.contains(candidate.lowercased()) {
                return candidate
            }
            index += 1
        }
    }
}
