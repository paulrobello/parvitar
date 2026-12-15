# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Parvitar is a macOS virtual camera app that tracks facial expressions via the webcam and renders an animated avatar (3D VRM or 2D pixel sprites), outputting to a CoreMediaIO system extension that appears as a virtual camera in apps like Zoom.

**Stack:** Swift 6.0, SwiftUI, macOS 15+, RealityKit, Vision, CoreMediaIO, Metal

## Build Commands

```bash
make build          # xcodegen generate + xcodebuild (Debug)
make build-release  # Release configuration
make test           # Run unit tests
make lint           # SwiftLint (brew install swiftlint)
make fmt            # SwiftFormat (brew install swiftformat)
make checkall       # fmt + lint + build + validate-extension-layout + test
make clean          # Remove build artifacts
make install        # Build + copy to /Applications/ (REQUIRED for extension)
make run            # install + open from /Applications/
make xcode          # Generate and open in Xcode
make extension-status        # Check if extension is registered
make extension-uninstall     # Deactivate the system extension
make extension-reset         # Global reset of macOS extension state (use when stuck)
make validate-extension-layout  # Verify extension is in both legacy and macOS 26+ paths
```

**Critical:** The Xcode project (`*.xcodeproj`) is generated from `project.yml` by XcodeGen and is gitignored. Always use `make build` (which runs `xcodegen generate` first) rather than building stale project files. After editing `project.yml`, run `make generate`.

## Running & Testing the Extension

The app **must run from `/Applications/`** for the system extension to install on macOS 26+. Running from Xcode's DerivedData path fails with a misleading "Code 4: Extension not found" error — the real cause is sysextd policy rejecting apps outside `/Applications/` without a Developer ID certificate.

**Workflow:** `make run` (builds, copies to /Applications, launches), then click **Install Extension** in the app.
If user approval is required, the app shows **awaiting approval** and waits (no timeout failure).
Approve in **System Settings → General → Login Items & Extensions → Camera Extensions**.

**Verify extension:** `make extension-status` (or `systemextensionsctl list | grep -i parvitar`)
**Debug extension:** Console.app → filter "parvitar" or "sysextd"

`ParvitarExtension.mobileconfig` is for MDM deployment policy; manual local profile install is not part of the dev workflow.

The extension runs as a separate process — its logs are not in the Xcode console.

**macOS 26+ dual embedding:** The extension bundle must exist in both `Contents/Library/SystemExtensions/` (legacy) and `Contents/Extensions/` (macOS 26+). `make validate-extension-layout` checks both paths. If only one path exists, sysextd may silently fail on new OS versions.

## Architecture

```
Camera → CameraManager → VisionTracker → BlendshapeData (52 ARKit coefficients)
                              ↓                   ↓
                       Hand poses         VRMAvatarRenderer | PixelAvatarRenderer | ProceduralAvatarRenderer
                                                  ↓
                                            CVPixelBuffer
                                        ↙                ↘
                                PreviewView        SinkStreamManager → Extension → Video Apps
```

**PipelineManager** (`Parvitar/App/PipelineManager.swift`) orchestrates the entire pipeline: capture → tracking → rendering → output. It is split into extension files for clarity:
- `PipelineManager+Lifecycle.swift` — start/stop, renderer switching
- `PipelineManager+RendererSync.swift` — syncing AppState settings → renderer
- `PipelineManager+ProceduralSync.swift` — syncing procedural avatar settings
- `PipelineManager+Audio.swift` — microphone level tracking for mouth animation

**Two targets, two processes:**
- **Parvitar** — main app (camera, tracking, rendering, UI)
- **ParvitarExtension** — CMIO camera extension (receives frames via sink stream, outputs via source stream)
- IPC: `DistributedNotificationCenter` with app group `QMLVG482FY.dev.probello.Parvitar.Extension`

**Shared/** contains code shared between both targets (constants, notification names, pixel buffer helpers).

### Key Protocols
- `FaceTrackingEngine` — implemented by `VisionTracker` (production) and `MockTracker` (testing)
- `AvatarRenderer` — implemented by `VRMAvatarRenderer` (3D), `PixelAvatarRenderer` (2D sprites), `ProceduralAvatarRenderer` (Core Graphics), `MockRenderer` (test pattern)

### File Extension Pattern
Large classes are split into `+Category` extension files. `VisionTracker` is split into: `+Blendshapes`, `+Calibration`, `+Capture`, `+Gestures`, `+Pose`, `+Smoothing`. `AppState` into: `+Calibration`, `+Persistence`, `+ProceduralPresets`.

### State Management
- `AppState` (`@Observable`) — app-wide settings persisted to UserDefaults
- `PipelineManager` (`@Observable`) — runtime pipeline state
- SwiftUI views receive state via `.environment()`

## VRM & Vision Quirks

**VRM orientation:** VRM 0.x faces −Z and VRM 1.0 faces +Z. The RealityKit renderer rotates only 0.x models to face the camera at +Z and adjusts head pitch and roll accordingly. Mirror mode reverses yaw and roll.

**VRMKit 0.12.0:** Supports VRM 0.x and 1.0 through `VRMEntityLoader(withData:)`. RealityKit renders to a Metal texture that is read back as a BGRA pixel buffer for the preview and virtual camera.

**Vision framework (macOS):** `observation.yaw`/`.pitch` return nil for small angles — use landmark-based estimation as fallback. Landmark `normalizedPoints` are already in face bounding box 0-1 coords; do not divide by `boundingBox.height` again.

## SwiftUI macOS Gotchas

- **Buttons inside `List` rows:** Must add `.buttonStyle(.borderless)` or the List row consumes clicks
- **Sliders with `@Observable`:** Drag breaks because value changes trigger re-render. Use a wrapper component with `@State` local value, sync to model on `onEditingChanged` (see `TuningSlider` in MainWindow.swift)
- **`.fileImporter` inside `List`:** Doesn't show the open panel. Use `NSOpenPanel` directly

## Pixel Renderer

Uses full-image sprite swap (no compositing) to avoid AI sprite seam artifacts. 14 sprite variants in priority order: head tilt > surprised > angry > blink+talk > eye gaze > mouth > base. Sprites located in `Resources/DefaultSprites/`.

## Procedural Renderer

Core Graphics avatar: draws a face + optional hands using `CGContext`. Appearance is controlled entirely by `ProceduralAvatarTypes.swift` enums (`ProceduralStyle`, `ProceduralDrawingStyle`, `ProceduralHairStyle`, `ProceduralHandStyle`). Presets are captured into `ProceduralAvatarPreset` (saved via `AppState+ProceduralPresets.swift`). Hand calibration maps Vision wrist positions to face-relative coords using `ProceduralHandCalibration` affine correction.

## Hand Tracking & IK

`VisionTracker+Gestures.swift` uses Vision `VNDetectHumanHandPoseRequest` to get 21 joint positions per hand. `HandGestureRecognizer` classifies poses (thumbs-up, peace, etc.). `VRMHandIKMath` converts normalized wrist coords to 3D targets and solves two-bone arm IK (shoulder → elbow → wrist) for VRM models.

## Code Signing

- Development Team: `QMLVG482FY` (personal)
- Bundle IDs: `dev.probello.Parvitar`, `dev.probello.Parvitar.Extension`
- Currently uses "Apple Development" cert — extension requires `/Applications/` location
- Production deployment needs "Developer ID Application" cert ($99/yr Apple Developer Program) + notarization

## Conventions

- `@MainActor` on all UI and renderer classes
- `@Observable` / `@Bindable` (not legacy `@ObservableObject` / `@ObservedObject`)
- `os.Logger` with subsystem `dev.probello.parvitar`
- Security-scoped bookmarks for sandbox file access (avatar model, sprite directory, background image)
- SPDX license headers: `// SPDX-License-Identifier: MIT`
- Output resolution: 1280×720 @ 30fps (configurable in `Shared/Constants.swift`)
