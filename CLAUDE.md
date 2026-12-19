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

**Critical:** The Xcode project (`*.xcodeproj`) is generated from `project.yml` by XcodeGen and is gitignored. Always use `make build` (which runs `xcodegen generate` first) rather than building stale project files. After editing `project.yml`, run `make generate`. XcodeGen discovers resources through `sources`. Only the registered portrait and hand sheet in `DefaultSprites` ship with the app. The full-size originals stay in the repository.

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

`renderFrame(appState:)` is internal (not private) so tests can drive it (`Tests/ParvitarTests/PipelinePreviewTests.swift`). Model loads are generation-guarded (`loadGeneration`) so a superseded load cannot overwrite status, and stale camera callbacks are rejected via `sessionID`.

**Two targets, two processes:**
- **Parvitar** — main app (camera, tracking, rendering, UI); app-side CMIO plumbing (`ExtensionInstaller`, `ExtensionBridge`, `SinkStreamManager`) in `Parvitar/VirtualCamera/`
- **ParvitarExtension** — CMIO camera extension (receives frames via sink stream, outputs via source stream)
- IPC: Darwin notifications (payload-less signals, `ParvitarNotification` in `Shared/NotificationNames.swift`) plus app group `QMLVG482FY.dev.probello.Parvitar.Extension` (UserDefaults suite for data)

**Shared/** contains code shared between both targets (constants, notification names, pixel buffer helpers, virtual camera output/telemetry/fallback settings).

### Key Protocols
- `FaceTrackingEngine` — implemented by `VisionTracker` (production) and `MockTracker` (testing)
- `AvatarRenderer` — implemented by `VRMAvatarRenderer` (3D), `PixelAvatarRenderer` (2D sprites), `ProceduralAvatarRenderer` (Core Graphics), `MockRenderer` (test pattern)

### File Extension Pattern
Large classes are split into `+Category` extension files (also `PipelineManager`, `ProceduralAvatarRenderer`, `MainWindow`). `VisionTracker` is split into: `+Blendshapes`, `+Calibration`, `+Capture`, `+Gestures`, `+Pose`, `+Smoothing`. `AppState` into: `+Calibration`, `+Persistence`, `+ProceduralPresets`. `ProceduralAvatarRenderer` into: `+Accessories`, `+Drawing`, `+Hair`, `+HandCalibration`, `+Hands`, `+SketchStyle`.

### State Management
- `AppState` (`@Observable`) — app-wide settings persisted to UserDefaults
- `PipelineManager` (`@Observable`) — runtime pipeline state
- SwiftUI views receive state via `.environment()`

## VRM & Vision Quirks

**VRM orientation:** VRM 0.x faces −Z and VRM 1.0 faces +Z. The RealityKit renderer rotates 0.x models to face +Z before recording rest orientations. Head and neck rotations use those scene-space orientations because local axes vary by rig. Mirror mode reverses yaw, roll, horizontal translation and gaze, and swaps independent blinks.

**VRMKit 0.12.0:** Supports VRM 0.x and 1.0 through `VRMEntityLoader(withData:)`. RealityKit renders to a Metal texture that is read back as a BGRA pixel buffer for the preview and virtual camera.

**Vision framework (macOS):** `observation.yaw`/`.pitch` return nil for small angles — use landmark-based estimation as fallback. Landmark `normalizedPoints` are already in face bounding box 0-1 coords; do not divide by `boundingBox.height` again.

## SwiftUI macOS Gotchas

- **Buttons inside `List` rows:** Must add an explicit button style (e.g. `.bordered`, as `AvatarPickerView` does) or the List row consumes clicks
- **Tracking sliders:** `TuningSlider` binds directly to `AppState`. Keep tuning controls outside the sidebar `List` so slider drags remain responsive.
- **`.fileImporter` inside `List`:** Doesn't show the open panel. Use `NSOpenPanel` directly (as `AvatarPickerView`, `BackgroundPickerView`, `MainWindow+PresetActions` do)

## Pixel Renderer

The bundled renderer loads `pixel_portrait.png` and `pixel_hands.png` from `Parvitar/Resources/DefaultSprites/`. `PixelPose` resolves tracked and manual input. `PixelPortrait` draws head, face, body and hands in a 58×58 coordinate system with nearest-neighbor sampling. The mirror transform applies once to the avatar. The background stays fixed. Vision applies global expression sensitivity before rendering.

The neutral sprite is a 58×58 point sample of `par-stardew-avatar.png`, with only the connected black backdrop cleared (3% flood-fill tolerance). The transparent six-pose hand sheet was generated with Higgsfield Nano Banana 3 from the same portrait and point-sampled to 96×64. Its 32×32 cells run left to right in two rows, with thumbs up, thumbs down and peace above heart, point and open palm. Custom folders retain the full-image `base.png` and optional variant convention.

## Procedural Renderer

Core Graphics avatar: draws a face + optional hands using `CGContext`. Appearance is controlled entirely by `ProceduralAvatarTypes.swift` enums (`ProceduralStyle`, `ProceduralDrawingStyle`, `ProceduralHairStyle`, `ProceduralHandStyle`). Presets are captured into `ProceduralAvatarPreset` (saved via `AppState+ProceduralPresets.swift`). Hand calibration maps Vision wrist positions to face-relative coords using `ProceduralHandCalibration` affine correction.

## Hand Tracking & IK

`VisionTracker+Capture.swift` configures Vision `VNDetectHumanHandPoseRequest` (21 joints per hand). `HandGestureRecognizer.swift` classifies poses (thumbsUp, thumbsDown, peace, heart, point, openPalm). `VRMHandIKMath.FrontView` projects each wrist through the preview camera onto an estimated depth plane before solving the elbow within the rig's reach. Orbit changes the viewpoint around the pose. Mirror mode swaps the driven arms and reflects horizontal motion once. `VRMHandPose` estimates palm orientation, curl and spread from landmarks. `VRMFingerRig` applies these relative to the model's rest axes. Palm orientation requires at least two mapped non-thumb knuckles. Models without finger bones still track wrist position.

## Code Signing

- Development Team: `QMLVG482FY` (personal)
- Bundle IDs: `dev.probello.Parvitar`, `dev.probello.Parvitar.Extension`
- Local builds use the "Apple Development" cert and must run from `/Applications/` for the extension to activate
- Releases are signed with "Developer ID Application", notarized and stapled by `.github/workflows/release.yml`. The restricted `com.apple.developer.system-extension.install` entitlement needs `Contents/embedded.provisionprofile`, a Developer ID profile listing the certificate that signed the app.

## Versioning

- The app's version and build come from `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`. Local builds report 0.1.0 (1). The release workflow stamps the tag version (`v0.1.6` → 0.1.6) and its run number, and fails if the built app disagrees.
- The camera extension's version and build are literals in `ParvitarExtension/Info.plist`. Raise its `CFBundleVersion` whenever the extension's code changes: macOS only replaces an installed extension with a higher version or build, and it can only uninstall the build bundled in the running app.

## Conventions

- `@MainActor` on all UI and renderer classes
- `@Observable` / `@Bindable` for app state (`AppState`, `PipelineManager`); legacy `ObservableObject` survives only on CMIO plumbing (`CameraManager`, `ExtensionBridge`, `SinkStreamManager`)
- `os.Logger` with subsystem `dev.probello.parvitar`
- The VRM model uses a security-scoped bookmark. The pixel sprite and background pickers keep session URLs.
- SPDX license headers: `// SPDX-License-Identifier: MIT`
- Output resolution: 1280×720 @ 30fps (configurable in `Shared/Constants.swift`)
