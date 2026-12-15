# Parvitar

Parvitar is a macOS virtual camera app that tracks your face through the webcam and renders an animated avatar, outputting the result as a system-wide camera device through a CoreMediaIO (CMIO) camera extension. Video apps such as Zoom or Teams see "Parvitar Camera" and receive the avatar stream.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Screenshots](#screenshots)
- [Requirements](#requirements)
- [Getting Started](#getting-started)
- [Architecture](#architecture)
- [Output Formats](#output-formats)
- [Development](#development)
- [Troubleshooting](#troubleshooting)
- [Related Documentation](#related-documentation)
- [License](#license)

## Overview

Parvitar captures webcam video, derives facial expressions with the Vision framework, and renders an animated avatar at real time. A companion CoreMediaIO system extension exposes the rendered frames as a virtual camera that any macOS video app can select. The main app and the extension run as separate processes; frames travel over CMIO streams and control signals over Darwin notifications.

The project targets macOS 15.0+, is built with Swift 6.0 and SwiftUI, and uses XcodeGen to generate the Xcode project from `project.yml`.

## Features

- **Face tracking:** 52 ARKit-compatible blendshape coefficients derived from Vision face landmarks, with smoothing and calibration.
- **Three avatar styles plus a test pattern:**
  - **VRM 3D:** VRM 0.x and 1.0 models rendered with RealityKit, with mirror mode (enabled by default) and two-bone arm IK for hand poses.
  - **Pixel 2D:** full-image sprite swap from variant sprites (eyes, mouth, expressions, head tilt) with no compositing, avoiding sprite seam artifacts.
  - **Procedural:** a Core Graphics avatar with configurable style, hair, accessories, and optional drawn hands.
  - **Test Pattern:** an animated debug pattern for pipeline verification.
- **Hand tracking:** per-hand joint positions (21 joints per hand), gesture recognition (thumbs up, thumbs down, peace, finger heart, point, open palm), and an arcade-style calibration flow.
- **Audio-driven mouth:** microphone level drives jaw movement when the microphone is enabled.
- **Emotes:** one-click VRM expression presets (joy, angry, sad, fun, blink, and vowel mouth shapes) plus manual eye, mouth, and head-tilt controls for the pixel avatar.
- **Virtual camera output:** selectable output profiles and extension-side fallback (color bars or a chosen image) when avatar frames are unavailable.
- **Status-aware preview:** the preview keeps loading, error, and paused states visible while the pipeline continues emitting fallback frames to the virtual camera.

## Screenshots

The three avatar styles with live face tracking, shown in the main window. Each frame is emitted to the virtual camera and to the preview; the status bar reports FPS, tracking state, hand gestures, and whether a video app is receiving output.

| VRM 3D | Pixel 2D | Procedural |
| --- | --- | --- |
| ![VRM 3D avatar rendered with RealityKit](docs/screenshots/vrm-3d.png) | ![Pixel 2D avatar from full-image sprite swap](docs/screenshots/pixel-2d.png) | ![Procedural Core Graphics avatar with hand tracking](docs/screenshots/procedural.png) |

## Requirements

- A Mac running macOS 15.0 or later
- Xcode
- XcodeGen (`brew install xcodegen`)
- SwiftLint and SwiftFormat for the `lint` and `fmt` targets (`brew install swiftlint swiftformat`)
- An Apple Developer team for code signing (the project uses team `QMLVG482FY` with automatic signing and hardened runtime enabled)

## Getting Started

The app must run from `/Applications` for the camera extension to install. The system extension daemon (`sysextd`) rejects apps outside `/Applications` unless they carry a Developer ID certificate, so running a development build from Xcode's DerivedData path fails with a misleading "Code 4: Extension not found" error whose real cause is this location policy.

1. **Clone and install the app.** This generates the Xcode project from `project.yml`, builds, and copies the app to `/Applications`.

   ```bash
   make install
   ```

2. **Launch Parvitar and click Install Extension.** If user approval is required, the app shows an awaiting-approval state and waits; it does not time out.

3. **Approve the extension in System Settings** under General > Login Items & Extensions > Camera Extensions.

4. **Verify the extension is registered.**

   ```bash
   make extension-status
   ```

   You can also run `make validate-extension-layout` after a build to confirm the extension bundle is embedded in both the legacy `Contents/Library/SystemExtensions/` path and the macOS 26+ `Contents/Extensions/` path.

5. **Select "Parvitar Camera" in a video app** and start the pipeline in Parvitar. The preview shows your avatar; the video app receives the rendered frames.

## Architecture

The main app and the extension are two separate targets and processes. The app orchestrates capture, tracking, and rendering; the extension presents the CMIO camera device and forwards frames to client apps.

```mermaid
graph TD
    Camera[CameraManager<br/>AVCaptureSession]
    Tracker[VisionTracker<br/>face landmarks + hand poses]
    Blendshapes[BlendshapeData<br/>52 ARKit coefficients]
    Audio[AudioManager<br/>microphone level]
    Renderer[AvatarRenderer<br/>VRM / Pixel / Procedural / Mock]
    Buffer[CVPixelBuffer BGRA]
    Preview[PreviewView]
    Sink[SinkStreamManager<br/>CMIO sink stream]
    Extension[ParvitarExtension<br/>system extension process]
    Source[ExtensionSourceStream<br/>CMIO source stream]
    Apps[Video apps<br/>Zoom, Teams, ...]

    Camera --> Tracker
    Tracker --> Blendshapes
    Audio --> Blendshapes
    Blendshapes --> Renderer
    Renderer --> Buffer
    Buffer --> Preview
    Buffer --> Sink
    Sink --> Extension
    Extension --> Source
    Source --> Apps

    class Camera,Tracker,Audio info
    class Blendshapes data
    class Renderer primary
    class Buffer data
    class Preview,Apps external
    class Sink,Source active
    class Extension success

    classDef primary fill:#e65100,stroke:#ff9800,stroke-width:3px,color:#ffffff
    classDef active fill:#1b5e20,stroke:#4caf50,stroke-width:2px,color:#ffffff
    classDef success fill:#2e7d32,stroke:#66bb6a,stroke-width:2px,color:#ffffff
    classDef info fill:#0d47a1,stroke:#2196f3,stroke-width:2px,color:#ffffff
    classDef data fill:#1a237e,stroke:#3f51b5,stroke-width:2px,color:#ffffff
    classDef external fill:#4a148c,stroke:#9c27b0,stroke-width:2px,color:#ffffff
```

`PipelineManager` (`Parvitar/App/PipelineManager.swift` and its `+Lifecycle`, `+RendererSync`, `+ProceduralSync`, and `+Audio` extension files) orchestrates the pipeline from capture to output.

### Source Layout

```text
Parvitar/            Main app target
├── App/             PipelineManager, AppState, app lifecycle
├── Capture/         CameraManager, AudioManager, permission helpers
├── Tracking/        VisionTracker (+Blendshapes/Calibration/Capture/Gestures/Pose/Smoothing),
│                    BlendshapeData, HandGestureRecognizer, MockTracker
├── Rendering/       VRMAvatarRenderer, PixelAvatarRenderer, ProceduralAvatarRenderer, MockRenderer
├── UI/              SwiftUI views (MainWindow, PreviewView, tuning panels, avatar picker)
└── VirtualCamera/   ExtensionInstaller, ExtensionBridge, SinkStreamManager
ParvitarExtension/   CMIO camera extension target (ExtensionDevice, streams)
Shared/              Constants, notification names, pixel buffer helpers, camera settings
Tests/ParvitarTests/ Unit tests (run via `make test`)
```

### IPC Between App and Extension

- **Frames** flow through CoreMediaIO: the app feeds a sink stream via `SinkStreamManager`, and the extension re-emits frames on its source stream to client apps.
- **Control signals** use Darwin notifications (`CFNotificationCenter`), which carry no payload. Notification names live in `Shared/NotificationNames.swift` (start/stop streaming, extension ready, client connected/disconnected, fallback and output profile changes).
- **Shared data** (output profile, fallback configuration) is stored in App Group defaults under the group `QMLVG482FY.dev.probello.Parvitar.Extension`.

## Output Formats

The virtual camera reports one of three output profiles, selected in the app and stored in App Group defaults (`Shared/VirtualCameraOutputSettings.swift`):

| Profile | Resolution | Frame rate |
| --- | --- | --- |
| 720p30 (default) | 1280x720 | 30 FPS |
| 1080p30 | 1920x1080 | 30 FPS |
| 720p60 | 1280x720 | 60 FPS |

The default capture resolution and frame rate (1280x720 at 30 FPS) are defined in `Shared/Constants.swift`, along with the camera device name ("Parvitar Camera") and the stable device UUID.

## Development

The Xcode project (`Parvitar.xcodeproj`) is generated from `project.yml` by XcodeGen and is gitignored. Never edit the project file directly; change `project.yml` and run `make generate` (or `make xcode` to generate and open in Xcode).

| Target | Purpose |
| --- | --- |
| `make build` | Generate the project and build (Debug) |
| `make build-release` | Build in Release configuration |
| `make test` | Run the `ParvitarTests` unit tests |
| `make lint` | Run SwiftLint against `.swiftlint.yml` |
| `make fmt` | Run SwiftFormat against `.swiftformat` |
| `make checkall` | Full local gate: fmt, lint, build, extension layout validation, tests |
| `make install` | Build and copy the app to `/Applications` |
| `make run` | Install, relaunch from `/Applications` |
| `make extension-status` | Show registered Parvitar system extensions |
| `make extension-uninstall` | Deactivate the system extension |
| `make extension-reset` | Global system extension state reset (affects all extensions) |
| `make validate-extension-layout` | Verify dual extension embedding for macOS 26+ |
| `make clean` | Remove build artifacts |

Code conventions: SPDX MIT license headers on source files, `@MainActor` on UI and renderer classes, `@Observable`/`@Bindable` state (legacy `ObservableObject` survives only on CMIO plumbing), `os.Logger` with subsystem `dev.probello.parvitar`, security-scoped bookmarks for sandboxed file access, and large classes split into `+Category` extension files (for example `VisionTracker+Smoothing`).

## Troubleshooting

### Extension not found (Code 4) after running from Xcode

**Cause:** The app was launched from Xcode's DerivedData path. `sysextd` only accepts extension installs from apps in `/Applications` without a Developer ID certificate.

**Fix:** Run `make run` (or `make install` then open the app from `/Applications`), then click Install Extension again.

**Verify:** `make extension-status` lists the extension.

### Extension stuck awaiting approval

Check System Settings > General > Login Items & Extensions > Camera Extensions and approve Parvitar there. The app waits for approval and does not time out. For detailed bundle checks, run `./diagnose-extension.sh`. The extension runs as a separate process, so its logs appear in Console.app (filter on "parvitar" or "sysextd"), not in the Xcode console.

> **Warning:** `make extension-reset` resets global macOS system extension state and affects all system extensions, not only Parvitar. It usually requires admin rights.

### Extension embedded in only one bundle path

macOS 26+ expects the extension in `Contents/Extensions/` while the legacy path is `Contents/Library/SystemExtensions/`. If only one path exists, `sysextd` can silently fail. Rebuild and run `make validate-extension-layout`.

## Related Documentation

- `docs/DOCUMENTATION_STYLE_GUIDE.md` — style guide for contributing documentation
- `CLAUDE.md` — contributor and agent notes covering build workflow and platform quirks (Vision framework behavior, VRM orientation, SwiftUI macOS gotchas)
- `ParvitarExtension.mobileconfig` — MDM deployment policy for the camera extension

## License

Source files are released under the MIT license (see the SPDX headers in each file). Copyright (c) 2025 Paul Robello.
