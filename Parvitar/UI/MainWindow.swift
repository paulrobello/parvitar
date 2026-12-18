// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Combine
import SwiftUI

/// Main application window with avatar preview, controls, and debug overlays.
struct MainWindow: View {
    @Environment(AppState.self) var appState
    @Environment(PipelineManager.self) var pipeline
    @State private var isCameraSectionExpanded = true
    @State private var isTrackingSectionExpanded = true
    @State private var isRenderingSectionExpanded = true
    @State private var isAvatarSectionExpanded = true
    @State private var isBackgroundSectionExpanded = false
    @State private var isEmotesSectionExpanded = false
    @State private var isGeneralSectionExpanded = false
    @State private var isExtensionControlsExpanded = false
    @State private var isTrackingTuningExpanded = false
    @State private var isPixelTuningExpanded = true
    @State private var isPixelManualExpanded = true
    @State private var isProceduralTuningExpanded = true
    @State var isHandCalibrationExpanded = false
    @State private var isVRMCameraExpanded = false
    @State var proceduralHandCalibrationStatus = "Run guided calibration to capture top, left, right, and chin."
    @State var isHandCalibrationInProgress = false
    @State var calibrationArcadeSession = CalibrationArcadeSession()
    @State var proceduralPresetName = ""
    @State var selectedProceduralPresetID: UUID?
    @State var proceduralPresetStatus = "Save a named preset to build one-click packs."
    @State var virtualCameraFallbackMode: VirtualCameraFallbackMode = VirtualCameraFallbackSettings.loadMode()
    @State var virtualCameraFallbackImageURL: URL? = VirtualCameraFallbackSettings.loadImageURL()
    @State var virtualCameraOutputProfile: VirtualCameraOutputProfile = VirtualCameraOutputSettings.loadProfile()
    @State var virtualCameraTelemetry: VirtualCameraTelemetrySnapshot = VirtualCameraTelemetry.load()
    @State var virtualCameraFallbackError: String?
    private let calibrationArcadeTimer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    private var runtimeBundlePath: String {
        Bundle.main.bundlePath
    }

    private var runtimeCanonicalBundlePath: String {
        URL(fileURLWithPath: runtimeBundlePath).resolvingSymlinksInPath().path
    }

    private var isRunningFromApplications: Bool {
        runtimeCanonicalBundlePath.hasPrefix("/Applications/")
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 250, ideal: 285, max: 430)
        } detail: {
            VStack(spacing: 0) {
                previewArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if appState.showBlendshapeDebug {
                    Divider()
                    BlendshapeDebugView(data: appState.latestBlendshapes)
                        .frame(height: 200)
                }

                Divider()
                statusBar
            }
        }
        .navigationTitle("Parvitar")
        .toolbar {
            ToolbarItem {
                Button {
                    if pipeline.isRunning {
                        pipeline.stop()
                        appState.isPipelineRunning = false
                    } else {
                        pipeline.start(appState: appState)
                        appState.isPipelineRunning = true
                    }
                } label: {
                    Label(
                        pipeline.isRunning ? "Stop" : "Start",
                        systemImage: pipeline.isRunning ? "stop.circle.fill" : "play.circle.fill"
                    )
                }
            }
        }
        .task {
            while !Task.isCancelled {
                virtualCameraTelemetry = VirtualCameraTelemetry.load()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onReceive(calibrationArcadeTimer) { now in
            tickCalibrationArcade(now.timeIntervalSinceReferenceDate)
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        @Bindable var state = appState
        return VStack(spacing: 0) {
            List {
                MainWindowCameraSection(isExpanded: $isCameraSectionExpanded)

                MainWindowTrackingSection(isExpanded: $isTrackingSectionExpanded)

                MainWindowRenderingSection(isExpanded: $isRenderingSectionExpanded)

                Section(isExpanded: $isAvatarSectionExpanded) {
                    AvatarPickerView()
                } header: {
                    Text("Avatar")
                }

                Section(isExpanded: $isBackgroundSectionExpanded) {
                    BackgroundPickerView()
                } header: {
                    Text("Background")
                }

                if appState.rendererType == .vrm {
                    Section(isExpanded: $isEmotesSectionExpanded) {
                        EmoteButtonGrid()
                    } header: {
                        Text("Emotes")
                    }
                }

                Section(isExpanded: $isGeneralSectionExpanded) {
                    Toggle("Launch at Login", isOn: $state.launchAtLogin)
                        .help("Automatically start Parvitar when you log in")

                    Toggle("Auto-start Pipeline", isOn: $state.autoStartPipeline)
                        .help("Automatically start the avatar pipeline when the app opens")
                } header: {
                    Text("General")
                }
            }
            .listStyle(.sidebar)
            .onAppear {
                if appState.autoStartPipeline, !pipeline.isRunning, NSClassFromString("XCTestCase") == nil {
                    pipeline.start(appState: appState)
                    appState.isPipelineRunning = true
                }
                if selectedProceduralPresetID == nil {
                    selectedProceduralPresetID = appState.proceduralAvatarPresets.first?.id
                }
                reloadVirtualCameraFallbackSettings()
            }
            .onChange(of: pipeline.extensionInstaller.needsAttention, initial: true) { _, needsAttention in
                if needsAttention {
                    isExtensionControlsExpanded = true
                }
            }
            .onChange(of: selectedProceduralPresetID) { _, newValue in
                guard let preset = appState.proceduralAvatarPreset(id: newValue) else { return }
                proceduralPresetName = preset.name
            }
            .onChange(of: appState.proceduralAvatarPresets) { _, newValue in
                if let selectedID = selectedProceduralPresetID,
                   newValue.contains(where: { $0.id == selectedID }) {
                    return
                }
                selectedProceduralPresetID = newValue.first?.id
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    CollapsibleGroupBox("Extension", isExpanded: $isExtensionControlsExpanded) {
                        ExtensionControlsContent(
                            pipeline: pipeline,
                            isRunningFromApplications: isRunningFromApplications,
                            virtualCameraFallbackMode: $virtualCameraFallbackMode,
                            virtualCameraFallbackImageURL: $virtualCameraFallbackImageURL,
                            virtualCameraOutputProfile: $virtualCameraOutputProfile,
                            virtualCameraTelemetry: virtualCameraTelemetry,
                            virtualCameraFallbackError: $virtualCameraFallbackError,
                            onChooseFallbackImage: chooseVirtualCameraFallbackImage,
                            onClearFallbackImage: clearVirtualCameraFallbackImage
                        )
                    }

                    TrackingTuningContent(
                        appState: appState,
                        pipeline: pipeline,
                        isTrackingTuningExpanded: $isTrackingTuningExpanded
                    )

                    if appState.rendererType == .pixel {
                        PixelTuningContent(
                            appState: appState,
                            pipeline: pipeline,
                            isPixelTuningExpanded: $isPixelTuningExpanded,
                            isPixelManualExpanded: $isPixelManualExpanded
                        )
                    }

                    if appState.rendererType == .procedural {
                        CollapsibleGroupBox("Procedural Tuning", isExpanded: $isProceduralTuningExpanded) {
                            ProceduralTuningContent(
                                appState: appState,
                                pipeline: pipeline,
                                proceduralPresetName: $proceduralPresetName,
                                selectedProceduralPresetID: $selectedProceduralPresetID,
                                proceduralPresetStatus: $proceduralPresetStatus,
                                isHandCalibrationExpanded: $isHandCalibrationExpanded,
                                isHandCalibrationInProgress: isHandCalibrationInProgress,
                                calibrationArcadeSession: calibrationArcadeSession,
                                proceduralHandCalibrationStatus: proceduralHandCalibrationStatus,
                                onSaveCurrentPreset: saveCurrentProceduralPreset,
                                onApplySelectedPreset: applySelectedProceduralPreset,
                                onRenameSelectedPreset: renameSelectedProceduralPreset,
                                onDuplicateSelectedPreset: duplicateSelectedProceduralPreset,
                                onDeleteSelectedPreset: deleteSelectedProceduralPreset,
                                onApplyPreset: applyProceduralPreset,
                                onToggleCalibrationArcade: toggleCalibrationArcade,
                                onCaptureHandCalibration: captureHandCalibration,
                                onResetHandCalibration: {
                                    stopCalibrationArcade()
                                    pipeline.resetProceduralHandCalibration(appState: appState)
                                    proceduralHandCalibrationStatus = "Hand calibration reset."
                                },
                                calibrationButtonTint: calibrationButtonTint
                            )
                        }
                    }

                    if appState.rendererType == .vrm {
                        VRMCameraTuningContent(isVRMCameraExpanded: $isVRMCameraExpanded)
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Preview Area

    private var previewArea: some View {
        ZStack(alignment: .topTrailing) {
            PreviewView(calibrationOverlay: calibrationPreviewOverlay)

            if !appState.useMockTracker {
                Button("Recalibrate") {
                    if let vision = pipeline.visionTracker {
                        pipeline.resetTrackingStabilizationState()
                        vision.recalibrate()
                    }
                }
                .buttonStyle(.borderedProminent)
                .help("Reset face calibration — look straight at the camera with a neutral expression")
                .padding(.top, 20)
                .padding(.trailing, 24)
            }
        }
    }

    private var calibrationPreviewOverlay: CalibrationPreviewOverlayState? {
        guard calibrationArcadeSession.isRunning, let activePoint = calibrationArcadeSession.activePoint else {
            return nil
        }
        let remaining = max(
            0,
            calibrationArcadeSession.pointDuration * (1 - calibrationArcadeSession.holdProgress)
        )
        return CalibrationPreviewOverlayState(
            activePoint: activePoint,
            completedPoints: calibrationArcadeSession.completedPoints,
            progress: calibrationArcadeSession.holdProgress,
            secondsRemaining: remaining
        )
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        MainWindowStatusBar(appState: appState, pipeline: pipeline)
    }
}

// MARK: - Tuning Slider

/// A compact collapsible group used in the controls sidebar.
struct CollapsibleGroupBox<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    init(
        _ title: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        _isExpanded = isExpanded
        self.content = content
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .animation(.easeInOut(duration: 0.15), value: isExpanded)
                            .foregroundStyle(.secondary)

                        Text(title)
                            .font(.headline)

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    VStack(alignment: .leading, spacing: 10) {
                        content()
                    }
                    .padding(.top, 6)
                }
            }
        }
    }
}
