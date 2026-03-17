// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import Foundation
import UniformTypeIdentifiers

extension MainWindow {
    func saveCurrentProceduralPreset() {
        let trimmedName = proceduralPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let preset = appState.saveProceduralAvatarPreset(named: trimmedName) else { return }

        selectedProceduralPresetID = preset.id
        proceduralPresetName = preset.name
        proceduralPresetStatus = "Saved \"\(preset.name)\" preset."
    }

    func applySelectedProceduralPreset() {
        guard let preset = appState.proceduralAvatarPreset(id: selectedProceduralPresetID) else { return }
        applyProceduralPreset(preset)
    }

    func renameSelectedProceduralPreset() {
        guard let selectedID = selectedProceduralPresetID else { return }
        let trimmedName = proceduralPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        if let renamed = appState.renameProceduralAvatarPreset(id: selectedID, to: trimmedName) {
            selectedProceduralPresetID = renamed.id
            proceduralPresetName = renamed.name
            proceduralPresetStatus = "Renamed preset to \"\(renamed.name)\"."
        } else {
            proceduralPresetStatus = "Rename failed. Use a unique preset name."
        }
    }

    func duplicateSelectedProceduralPreset() {
        guard let selectedID = selectedProceduralPresetID else { return }
        let trimmedName = proceduralPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let preferredName = trimmedName.isEmpty ? nil : trimmedName

        guard let duplicate = appState.duplicateProceduralAvatarPreset(id: selectedID, named: preferredName) else {
            proceduralPresetStatus = "Duplicate failed. Select a preset to duplicate."
            return
        }
        selectedProceduralPresetID = duplicate.id
        proceduralPresetName = duplicate.name
        proceduralPresetStatus = "Duplicated preset as \"\(duplicate.name)\"."
    }

    func applyProceduralPreset(_ preset: ProceduralAvatarPreset) {
        appState.applyProceduralAvatarPreset(preset)
        pipeline.syncProceduralSettings(appState: appState)
        selectedProceduralPresetID = preset.id
        proceduralPresetName = preset.name
        proceduralPresetStatus = "Applied \"\(preset.name)\" preset."
    }

    func deleteSelectedProceduralPreset() {
        guard let selectedID = selectedProceduralPresetID else { return }
        let deletedName = appState.proceduralAvatarPreset(id: selectedID)?.name ?? "preset"
        appState.deleteProceduralAvatarPreset(id: selectedID)
        selectedProceduralPresetID = appState.proceduralAvatarPresets.first?.id
        proceduralPresetStatus = "Deleted \"\(deletedName)\" preset."
    }

    func reloadVirtualCameraFallbackSettings() {
        virtualCameraFallbackMode = VirtualCameraFallbackSettings.loadMode()
        virtualCameraFallbackImageURL = VirtualCameraFallbackSettings.loadImageURL()
        virtualCameraOutputProfile = VirtualCameraOutputSettings.loadProfile()
        virtualCameraTelemetry = VirtualCameraTelemetry.load()
    }

    func chooseVirtualCameraFallbackImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Select an image to show when the virtual camera has no incoming feed"

        guard panel.runModal() == .OK, let imageURL = panel.url else { return }

        let accessed = imageURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                imageURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            virtualCameraFallbackImageURL = try VirtualCameraFallbackSettings.saveImage(from: imageURL)
            virtualCameraFallbackMode = .image
            virtualCameraFallbackError = nil
            VirtualCameraFallbackSettings.saveMode(.image)
            ParvitarNotification.post(ParvitarNotification.fallbackConfigChanged)
        } catch {
            virtualCameraFallbackError = error.localizedDescription
        }
    }

    func clearVirtualCameraFallbackImage() {
        VirtualCameraFallbackSettings.clearImage()
        virtualCameraFallbackImageURL = nil
        if virtualCameraFallbackMode == .image {
            virtualCameraFallbackMode = .bars
            VirtualCameraFallbackSettings.saveMode(.bars)
        }
        virtualCameraFallbackError = nil
        ParvitarNotification.post(ParvitarNotification.fallbackConfigChanged)
    }
}
