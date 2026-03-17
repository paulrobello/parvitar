// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import SwiftUI

struct ProceduralTuningContent: View {
    let appState: AppState
    let pipeline: PipelineManager
    @Binding var proceduralPresetName: String
    @Binding var selectedProceduralPresetID: UUID?
    @Binding var proceduralPresetStatus: String
    @Binding var isHandCalibrationExpanded: Bool
    let isHandCalibrationInProgress: Bool
    let calibrationArcadeSession: CalibrationArcadeSession
    let proceduralHandCalibrationStatus: String
    let onSaveCurrentPreset: () -> Void
    let onApplySelectedPreset: () -> Void
    let onRenameSelectedPreset: () -> Void
    let onDuplicateSelectedPreset: () -> Void
    let onDeleteSelectedPreset: () -> Void
    let onApplyPreset: (ProceduralAvatarPreset) -> Void
    let onToggleCalibrationArcade: () -> Void
    let onCaptureHandCalibration: (ProceduralHandCalibrationPoint, String) -> Void
    let onResetHandCalibration: () -> Void
    let calibrationButtonTint: (ProceduralHandCalibrationPoint) -> Color

    private var isManualCalibrationCaptureDisabled: Bool {
        isHandCalibrationInProgress || calibrationArcadeSession.isRunning
    }

    private var isResetHandCalibrationDisabled: Bool {
        isHandCalibrationInProgress && !calibrationArcadeSession.isRunning
    }

    private func manualCaptureButton(
        _ title: String,
        point: ProceduralHandCalibrationPoint,
        captureLabel: String
    ) -> some View {
        Button(title) {
            onCaptureHandCalibration(point, captureLabel)
        }
        .buttonStyle(.borderedProminent)
        .tint(calibrationButtonTint(point))
        .disabled(isManualCalibrationCaptureDisabled)
    }

    var body: some View {
        @Bindable var state = appState
        Group {
            ProceduralPresetPacksSection(
                presets: appState.proceduralAvatarPresets,
                proceduralPresetName: $proceduralPresetName,
                selectedProceduralPresetID: $selectedProceduralPresetID,
                proceduralPresetStatus: proceduralPresetStatus,
                onSaveCurrentPreset: onSaveCurrentPreset,
                onApplySelectedPreset: onApplySelectedPreset,
                onRenameSelectedPreset: onRenameSelectedPreset,
                onDuplicateSelectedPreset: onDuplicateSelectedPreset,
                onDeleteSelectedPreset: onDeleteSelectedPreset,
                onApplyPreset: onApplyPreset
            )

            ProceduralEnumPicker(
                title: "Style",
                selection: $state.proceduralStyle,
                onChange: { pipeline.setProceduralStyle($0) }
            )

            ProceduralEnumPicker(
                title: "Drawing",
                selection: $state.proceduralDrawingStyle,
                onChange: { pipeline.setProceduralDrawingStyle($0) }
            )

            ProceduralEnumPicker(
                title: "Hands",
                selection: $state.proceduralHandStyle,
                onChange: { pipeline.setProceduralHandStyle($0) }
            )

            GroupBox("Base Colors") {
                ProceduralColorControl(
                    title: "Stroke Color",
                    color: $state.proceduralColor,
                    onChange: { pipeline.setProceduralColor($0) }
                )
                ProceduralColorControl(
                    title: "Head Fill",
                    color: $state.proceduralHeadFillColor,
                    onChange: { pipeline.setProceduralHeadFillColor($0) }
                )
                ProceduralColorControl(
                    title: "Hand Color",
                    color: $state.proceduralHandColor,
                    onChange: { pipeline.setProceduralHandColor($0) }
                )
                ProceduralColorControl(
                    title: "Hair Color",
                    color: $state.proceduralHairColor,
                    onChange: { pipeline.setProceduralHairColor($0) }
                )
                ProceduralColorControl(
                    title: "Mouth Color",
                    color: $state.proceduralMouthColor,
                    onChange: { pipeline.setProceduralMouthColor($0) }
                )
                ProceduralColorControl(
                    title: "Mouth Fill",
                    color: $state.proceduralMouthFillColor,
                    onChange: { pipeline.setProceduralMouthFillColor($0) }
                )
            }

            GroupBox("Eye Colors") {
                ProceduralColorControl(
                    title: "Eye Background",
                    color: $state.proceduralEyeBackgroundColor,
                    onChange: { pipeline.setProceduralEyeBackgroundColor($0) }
                )
                ProceduralColorControl(
                    title: "Eye Pupil",
                    color: $state.proceduralEyePupilColor,
                    onChange: { pipeline.setProceduralEyePupilColor($0) }
                )
                ProceduralColorControl(
                    title: "Eye Stroke",
                    color: $state.proceduralEyeStrokeColor,
                    onChange: { pipeline.setProceduralEyeStrokeColor($0) }
                )
            }

            GroupBox("Accessory Colors") {
                ProceduralColorControl(
                    title: "Necktie Fill",
                    color: $state.proceduralNecktieColor,
                    onChange: { pipeline.setProceduralNecktieColor($0) }
                )
                ProceduralColorControl(
                    title: "Antenna Color",
                    color: $state.proceduralAntennaColor,
                    onChange: { pipeline.setProceduralAntennaColor($0) }
                )
                ProceduralColorControl(
                    title: "Glasses Stroke",
                    color: $state.proceduralGlassesColor,
                    onChange: { pipeline.setProceduralGlassesColor($0) }
                )
                ProceduralColorControl(
                    title: "Glasses Fill",
                    color: $state.proceduralGlassesFillColor,
                    onChange: { pipeline.setProceduralGlassesFillColor($0) }
                )
                ProceduralColorControl(
                    title: "Earrings Color",
                    color: $state.proceduralEarringsColor,
                    onChange: { pipeline.setProceduralEarringsColor($0) }
                )
                ProceduralColorControl(
                    title: "Necklace Color",
                    color: $state.proceduralNecklaceColor,
                    onChange: { pipeline.setProceduralNecklaceColor($0) }
                )
                ProceduralColorControl(
                    title: "Beanie Color",
                    color: $state.proceduralBeanieColor,
                    onChange: { pipeline.setProceduralBeanieColor($0) }
                )
                ProceduralColorControl(
                    title: "DH Headphone Color",
                    color: $state.proceduralDHHeadphoneColor,
                    onChange: { pipeline.setProceduralDHHeadphoneColor($0) }
                )
            }

            ProceduralEnumPicker(
                title: "Hair",
                selection: $state.proceduralHairStyle,
                onChange: { pipeline.setProceduralHairStyle($0) }
            )

            ProceduralToggleControl(
                title: "Fill Spike Hair",
                isOn: $state.proceduralFillSpikeHair,
                isDisabled: appState.proceduralHairStyle != .spikes,
                helpText: "Fill spike hair triangles (applies only when Hair is Spikes)",
                onChange: { pipeline.setProceduralFillSpikeHair($0) }
            )

            ProceduralToggleControl(
                title: "Necktie",
                isOn: $state.proceduralShowNecktie,
                onChange: { pipeline.setProceduralShowNecktie($0) }
            )

            ProceduralToggleControl(
                title: "Antennae",
                isOn: $state.proceduralShowAntennae,
                onChange: { pipeline.setProceduralShowAntennae($0) }
            )

            ProceduralToggleControl(
                title: "Glasses",
                isOn: $state.proceduralShowGlasses,
                onChange: { pipeline.setProceduralShowGlasses($0) }
            )

            ProceduralToggleControl(
                title: "Earrings",
                isOn: $state.proceduralShowEarrings,
                onChange: { pipeline.setProceduralShowEarrings($0) }
            )

            ProceduralToggleControl(
                title: "Necklace",
                isOn: $state.proceduralShowNecklace,
                onChange: { pipeline.setProceduralShowNecklace($0) }
            )

            ProceduralToggleControl(
                title: "Beanie",
                isOn: $state.proceduralShowBeanie,
                onChange: { pipeline.setProceduralShowBeanie($0) }
            )

            ProceduralToggleControl(
                title: "DH Headphones",
                isOn: $state.proceduralShowDHHeadphones,
                onChange: { pipeline.setProceduralShowDHHeadphones($0) }
            )

            ProceduralToggleControl(
                title: "DH Microphone",
                isOn: $state.proceduralShowDHHeadphoneMic,
                onChange: { pipeline.setProceduralShowDHHeadphoneMic($0) }
            )

            ProceduralToggleControl(
                title: "Binary Eyes (Classic)",
                isOn: $state.proceduralUseBinaryEyes,
                helpText: "Use legacy eye behavior: each eye is either fully open or fully closed",
                onChange: { pipeline.setProceduralUseBinaryEyes($0) }
            )

            DisclosureGroup("Hand Calibration", isExpanded: $isHandCalibrationExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Guided calibration: move your hand to each target shown in the preview. " +
                            "Auto-captures every 3 seconds."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    CalibrationArcadeBoard(
                        activePoint: calibrationArcadeSession.activePoint,
                        completedPoints: calibrationArcadeSession.completedPoints
                    )
                    .frame(height: 170)
                    .padding(.vertical, 4)

                    HStack(spacing: 8) {
                        let buttonTitle = calibrationArcadeSession.isRunning
                            ? "Stop Guided Calibration"
                            : "Start Guided Calibration"
                        Button(buttonTitle) {
                            onToggleCalibrationArcade()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isHandCalibrationInProgress && !calibrationArcadeSession.isRunning)

                        if calibrationArcadeSession.isRunning {
                            Text(String(format: "%.1fs", calibrationArcadeSession.remainingTime))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            let confidence = Int((appState.proceduralHandCalibrationConfidence * 100).rounded())
                            Text(confidence > 0 ? "Saved confidence: \(confidence)%" : "Saved confidence: n/a")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if calibrationArcadeSession.isRunning {
                        let targetLabel = calibrationArcadeSession.activePoint?.rawValue ?? "Done"
                        let captureCountdown = max(
                            0,
                            calibrationArcadeSession.pointDuration * (1 - calibrationArcadeSession.holdProgress)
                        )
                        Text(
                            String(
                                format: "Target: %@ • Auto-capture in %.1fs",
                                targetLabel,
                                captureCountdown
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Divider()

                    Text("Manual Capture (Fallback)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        manualCaptureButton("Capture Top", point: .top, captureLabel: "top")
                        manualCaptureButton("Capture Bottom", point: .chin, captureLabel: "bottom")
                    }

                    HStack(spacing: 8) {
                        manualCaptureButton("Capture Left", point: .left, captureLabel: "left")
                        manualCaptureButton("Capture Right", point: .right, captureLabel: "right")
                    }

                    HStack(spacing: 8) {
                        Button("Reset Hand Calibration") {
                            onResetHandCalibration()
                        }
                        .foregroundStyle(.secondary)
                        .disabled(isResetHandCalibrationDisabled)
                    }

                    Text(proceduralHandCalibrationStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }

            ProceduralShapeSlidersSection(
                appState: appState,
                pipeline: pipeline
            )
        }
    }
}

private struct ProceduralShapeSlidersSection: View {
    let appState: AppState
    let pipeline: PipelineManager

    var body: some View {
        @Bindable var state = appState

        ProceduralSliderControl(
            label: "Eye Size",
            value: $state.proceduralEyeSize,
            range: 0.5 ... 4.0,
            step: 0.1,
            format: "%.1f",
            onChange: { pipeline.setProceduralEyeSize($0) }
        )

        ProceduralSliderControl(
            label: "Pupil Size",
            value: $state.proceduralPupilSize,
            range: 0.5 ... 3.0,
            step: 0.1,
            format: "%.1f",
            onChange: { pipeline.setProceduralPupilSize($0) }
        )

        ProceduralSliderControl(
            label: "Hand Size",
            value: $state.proceduralHandSize,
            range: 0.5 ... 2.5,
            step: 0.05,
            format: "%.2f",
            onChange: { pipeline.setProceduralHandSize($0) }
        )

        ProceduralSliderControl(
            label: "Arm Thickness",
            value: $state.proceduralArmThickness,
            range: 0.5 ... 3.0,
            step: 0.05,
            format: "%.2f",
            onChange: { pipeline.setProceduralArmThickness($0) }
        )

        ProceduralSliderControl(
            label: "Headline Thickness",
            value: $state.proceduralHeadlineThickness,
            range: 0.4 ... 3.0,
            step: 0.05,
            format: "%.2f",
            onChange: { pipeline.setProceduralHeadlineThickness($0) }
        )

        ProceduralSliderControl(
            label: "Eye Stroke Thickness",
            value: $state.proceduralEyeStrokeThickness,
            range: 0.4 ... 3.0,
            step: 0.05,
            format: "%.2f",
            onChange: { pipeline.setProceduralEyeStrokeThickness($0) }
        )

        ProceduralSliderControl(
            label: "Mouth Size",
            value: $state.proceduralMouthSize,
            range: 0.5 ... 4.0,
            step: 0.1,
            format: "%.1f",
            onChange: { pipeline.setProceduralMouthSize($0) }
        )

        ProceduralSliderControl(
            label: "Mouth Width",
            value: $state.proceduralMouthWidth,
            range: 0.5 ... 3.0,
            step: 0.1,
            format: "%.1f",
            onChange: { pipeline.setProceduralMouthWidth($0) }
        )

        ProceduralSliderControl(
            label: "Mouth Height",
            value: $state.proceduralMouthHeight,
            range: -1.0 ... 1.0,
            step: 0.05,
            format: "%.2f",
            onChange: { pipeline.setProceduralMouthHeight($0) }
        )
    }
}

private struct ProceduralPresetPacksSection: View {
    let presets: [ProceduralAvatarPreset]
    @Binding var proceduralPresetName: String
    @Binding var selectedProceduralPresetID: UUID?
    let proceduralPresetStatus: String
    let onSaveCurrentPreset: () -> Void
    let onApplySelectedPreset: () -> Void
    let onRenameSelectedPreset: () -> Void
    let onDuplicateSelectedPreset: () -> Void
    let onDeleteSelectedPreset: () -> Void
    let onApplyPreset: (ProceduralAvatarPreset) -> Void

    private var isPresetNameEmpty: Bool {
        proceduralPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GroupBox("Preset Packs") {
            HStack(spacing: 8) {
                TextField("Preset Name", text: $proceduralPresetName)
                    .textFieldStyle(.roundedBorder)

                Button("Save Current") {
                    onSaveCurrentPreset()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isPresetNameEmpty)
            }

            Picker("Saved Preset", selection: $selectedProceduralPresetID) {
                Text("Select Preset").tag(UUID?.none)
                ForEach(presets) { preset in
                    Text(preset.name).tag(UUID?.some(preset.id))
                }
            }
            .pickerStyle(.menu)
            .disabled(presets.isEmpty)

            HStack(spacing: 8) {
                Button("Apply Selected") {
                    onApplySelectedPreset()
                }
                .buttonStyle(.bordered)
                .disabled(selectedProceduralPresetID == nil)

                Button("Rename Selected") {
                    onRenameSelectedPreset()
                }
                .buttonStyle(.bordered)
                .disabled(selectedProceduralPresetID == nil || isPresetNameEmpty)

                Button("Duplicate Selected") {
                    onDuplicateSelectedPreset()
                }
                .buttonStyle(.bordered)
                .disabled(selectedProceduralPresetID == nil)

                Button("Delete Selected") {
                    onDeleteSelectedPreset()
                }
                .buttonStyle(.bordered)
                .foregroundStyle(.red)
                .disabled(selectedProceduralPresetID == nil)
            }

            if !presets.isEmpty {
                Text("One-click apply")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let presetColumns = [GridItem(.adaptive(minimum: 110), spacing: 8)]
                LazyVGrid(columns: presetColumns, alignment: .leading, spacing: 8) {
                    ForEach(presets) { preset in
                        Button(preset.name) {
                            onApplyPreset(preset)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Text(proceduralPresetStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProceduralEnumPicker<Value>: View where Value: CaseIterable & Hashable & RawRepresentable, Value.RawValue == String {
    let title: String
    @Binding var selection: Value
    let onChange: (Value) -> Void

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(Array(Value.allCases), id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .pickerStyle(.menu)
        .onChange(of: selection) { _, newValue in
            onChange(newValue)
        }
    }
}

private struct ProceduralColorControl: View {
    let title: String
    @Binding var color: NSColor
    let onChange: (NSColor) -> Void

    var body: some View {
        ColorPicker(title, selection: Binding(
            get: { Color(nsColor: color) },
            set: { color = NSColor($0) }
        ))
        .onChange(of: color) { _, newValue in
            onChange(newValue)
        }
    }
}

private struct ProceduralToggleControl: View {
    let title: String
    @Binding var isOn: Bool
    var isDisabled: Bool = false
    var helpText: String?
    let onChange: (Bool) -> Void

    var body: some View {
        Toggle(title, isOn: $isOn)
            .onChange(of: isOn) { _, newValue in
                onChange(newValue)
            }
            .disabled(isDisabled)
            .optionalHelp(helpText)
    }
}

private struct ProceduralSliderControl: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: String
    let onChange: (Double) -> Void

    var body: some View {
        TuningSlider(
            label: label,
            value: $value,
            range: range,
            step: step,
            format: format
        )
        .onChange(of: value) { _, newValue in
            onChange(newValue)
        }
    }
}

private extension View {
    @ViewBuilder
    func optionalHelp(_ text: String?) -> some View {
        if let text {
            help(text)
        } else {
            self
        }
    }
}

struct CalibrationArcadeBoard: View {
    let activePoint: ProceduralHandCalibrationPoint?
    let completedPoints: Set<ProceduralHandCalibrationPoint>

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let unit = side * 0.24
            let ringRadius = side * 0.085

            Canvas { context, _ in
                let headRect = CGRect(
                    x: center.x - unit,
                    y: center.y - unit,
                    width: unit * 2,
                    height: unit * 2
                )
                context.stroke(
                    Path(ellipseIn: headRect),
                    with: .color(.secondary.opacity(0.3)),
                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                )

                for point in CalibrationArcadeSession.orderedPoints {
                    let target = Self.boardPosition(
                        for: CalibrationArcadeSession.relativeTargetPosition(for: point),
                        center: center,
                        unit: unit
                    )
                    let rect = CGRect(
                        x: target.x - ringRadius,
                        y: target.y - ringRadius,
                        width: ringRadius * 2,
                        height: ringRadius * 2
                    )
                    let ringColor = ringColor(for: point)
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(ringColor),
                        style: StrokeStyle(lineWidth: 3)
                    )
                }
            }
        }
    }

    private func ringColor(for point: ProceduralHandCalibrationPoint) -> Color {
        if completedPoints.contains(point) {
            return .green
        }
        if activePoint == point {
            return .orange
        }
        return .secondary.opacity(0.55)
    }

    private static func boardPosition(for relative: CGPoint, center: CGPoint, unit: CGFloat) -> CGPoint {
        CGPoint(
            x: center.x + relative.x * unit,
            y: center.y - relative.y * unit
        )
    }
}
