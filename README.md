# Parvitar

[![CI](https://github.com/paulrobello/parvitar/actions/workflows/ci.yml/badge.svg)](https://github.com/paulrobello/parvitar/actions/workflows/ci.yml)
![Runs on MacOS](https://img.shields.io/badge/runs%20on-MacOS%2015%2B-blue)
![Arch AppleSilicon](https://img.shields.io/badge/arch-AppleSilicon-blue)
![License](https://img.shields.io/badge/license-MIT-green)

Parvitar is a macOS virtual camera app that tracks your face through the webcam and renders an animated avatar (3D VRM, 2D pixel sprites, or procedural Core Graphics), outputting the result as a system-wide camera device through a CoreMediaIO camera extension. Video apps such as Zoom or Teams see "Parvitar Camera" and receive the avatar stream.

[!["Buy Me A Coffee"](https://www.buymeacoffee.com/assets/img/custom_images/orange_img.png)](https://buymeacoffee.com/probello3)

| VRM 3D | Pixel 2D | Procedural |
| --- | --- | --- |
| ![VRM 3D avatar rendered with RealityKit](docs/screenshots/vrm-3d.png) | ![Pixel 2D portrait with live gestures](docs/screenshots/pixel-2d.png) | ![Procedural Core Graphics avatar with hand tracking](docs/screenshots/procedural.png) |

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Installation](#installation)
  - [Prebuilt release (signed and notarized)](#prebuilt-release-signed-and-notarized)
  - [Build from source](#build-from-source)
  - [Approving the camera extension](#approving-the-camera-extension)
- [Architecture](#architecture)
- [Output Formats](#output-formats)
- [Development](#development)
- [Troubleshooting](#troubleshooting)
- [Related Documentation](#related-documentation)
- [License](#license)

## Overview

Parvitar captures webcam video, derives facial expressions with the Vision framework, and renders an animated avatar in real time. A companion CoreMediaIO system extension exposes the rendered frames as a virtual camera that any macOS video app can select. The main app and the extension run as separate processes; frames travel over CMIO streams and control signals over Darwin notifications.

The project targets macOS 15.0+, is built with Swift 6.0 and SwiftUI, and uses XcodeGen to generate the Xcode project from `project.yml`.

## Features

- **Face tracking:** 52 ARKit-compatible blendshape coefficients derived from Vision face landmarks, with smoothing and calibration.
- **Three avatar styles plus a test pattern:**
  - **VRM 3D:** RealityKit renders VRM 0.x and 1.0 models with mirror mode enabled by default. The arms follow the tracked wrists within reach. The bundled avatar and other models with finger bones also follow palm turns, finger bends and spread. A single webcam can only estimate depth and wrist tilt. Add your own VRM from the Avatar section (free models at [VRoid Hub](https://hub.vroid.com)).
  - **Pixel 2D:** the bundled portrait combines head turns, tilt, gaze, independent blinks, speech and two tracked hands over your chosen background. Turn off **Symmetric Blink** to wink. **Pixel Manual Control** lets you combine poses without moving in front of the camera. **Choose Sprite Folder** still accepts a custom `base.png` and optional full-image variants. **Use Default** restores the animated portrait immediately.
  - **Procedural:** a Core Graphics avatar with configurable style, hair, accessories, and optional drawn hands.
  - **Test Pattern:** an animated debug pattern for pipeline verification.
- **Hand tracking:** per-hand joint positions (21 joints per hand), gesture recognition (thumbs up, thumbs down, peace, finger heart, point, open palm), and a guided calibration flow for the procedural avatar.
- **Audio-driven mouth:** microphone level drives jaw movement when the microphone is enabled.
- **Emotes:** one-click VRM expression presets (joy, angry, sad, fun, blink, and vowel mouth shapes) plus manual eye, mouth, and head-tilt controls for the pixel avatar.
- **Virtual camera output:** selectable output profiles and extension-side fallback (color bars or a chosen image) when avatar frames are unavailable.
- **Status-aware preview:** the preview keeps loading, error, and paused states visible while the pipeline continues emitting fallback frames to the virtual camera.

## Installation

New to Parvitar? Install the prebuilt release — it is signed with a Developer ID certificate and notarized, so Gatekeeper accepts it without warnings.

### Prebuilt release (signed and notarized)

1. Open the [latest release](https://github.com/paulrobello/parvitar/releases/latest) and download `parvitar-macos-notarized.zip`.
2. Unzip it and drag **Parvitar.app** into `/Applications`.
3. Launch Parvitar. The **Extension** section opens by itself with a setup guide. Click **Install Extension** and follow [Approving the camera extension](#approving-the-camera-extension).
4. Start the pipeline. Select "Parvitar Camera" in Zoom, Teams, or any other video app.

### Build from source

Prerequisites (build-time only):

- A Mac running macOS 15.0 or later
- Xcode
- XcodeGen (`brew install xcodegen`)
- SwiftLint and SwiftFormat for the lint and fmt targets (`brew install swiftlint swiftformat`)
- An Apple Developer team for code signing: edit `project.yml` and set `DEVELOPMENT_TEAM` to your team ID

Then:

```bash
git clone https://github.com/paulrobello/parvitar.git
cd parvitar
make install
```

`make install` generates the project from `project.yml`, builds, and copies the app to `/Applications`. To rebuild and relaunch in one step, use `make run`.

### Approving the camera extension

The app must run from `/Applications` for the camera extension to install. The system extension daemon (`sysextd`) rejects apps outside `/Applications` unless they carry a Developer ID certificate, so running a development build from Xcode's DerivedData path fails with a misleading "Code 4: Extension not found" error whose real cause is this location policy.

1. **Launch Parvitar and click Install Extension.** While the camera is not set up, the **Extension** section opens by itself and shows the steps, with the action for the current step. If user approval is required, the app shows an awaiting-approval state with an **Open System Settings** button and waits; it does not time out.
2. **Approve the extension in System Settings** under General > Login Items & Extensions > Camera Extensions.
3. **Verify the extension is registered.**

   ```bash
   make extension-status
   ```

   You can also run `make validate-extension-layout` after a build to confirm the extension bundle is embedded in both the legacy `Contents/Library/SystemExtensions/` path and the macOS 26+ `Contents/Extensions/` path.
4. **Select "Parvitar Camera" in a video app** and start the pipeline in Parvitar. The preview shows your avatar; the video app receives the rendered frames.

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
| `make install` | Build and copy the app to /Applications |
| `make run` | Install, relaunch from `/Applications` |
| `make extension-status` | Show registered Parvitar system extensions |
| `make extension-uninstall` | Deactivate the system extension |
| `make extension-reset` | Global system extension state reset (affects all extensions) |
| `make validate-extension-layout` | Verify dual extension embedding for macOS 26+ |
| `make clean` | Remove build artifacts |

Local builds report version 0.1.0 (1). Release builds take their version from the release tag (`v0.1.6` → 0.1.6) and their build number from the release workflow run.

Code conventions: SPDX MIT license headers on source files, `@MainActor` on UI and renderer classes, `@Observable`/`@Bindable` state (legacy `ObservableObject` survives only on CMIO plumbing), `os.Logger` with subsystem `dev.probello.parvitar`, security-scoped bookmarks for sandboxed file access, and large classes split into `+Category` extension files (for example `VisionTracker+Smoothing`).

## Troubleshooting

### Extension not found (Code 4) after running from Xcode

**Cause:** The app was launched from Xcode's DerivedData path. `sysextd` only accepts extension installs from apps in `/Applications` without a Developer ID certificate.

**Fix:** Run `make run` (or `make install` then open the app from `/Applications`), then click Install Extension again.

**Verify:** `make extension-status` lists the extension.

### Extension stuck awaiting approval

Check System Settings > General > Login Items & Extensions > Camera Extensions and approve Parvitar there. The app waits for approval and does not time out. For detailed bundle checks, run `./diagnose-extension.sh`. The extension runs as a separate process, so its logs appear in Console.app (filter on "parvitar" or "sysextd"), not in the Xcode console.

> **Warning:** `make extension-reset` resets global macOS system extension state and affects all system extensions, not only Parvitar. It usually requires admin rights.

### Parvitar camera shows the fallback instead of the avatar

**Cause:** The camera extension only accepts frames from Parvitar running as the installed app in `/Applications`. A copy launched from Downloads, a disk image or anywhere else is rejected, and the extension logs `Rejected sink producer client`.

**Fix:** Move Parvitar to `/Applications`, quit any other copy, and reopen it from there.

### Uninstall Extension fails with Code 4 after updating the app

**Cause:** macOS can only uninstall the camera extension build that is bundled inside the running app. After an app update the installed build is older than the bundled one, so the deactivation request returns `OSSystemExtensionErrorDomain error 4` (extension not found). The button is disabled in that state.

**Fix:** Click **Install Extension**. It replaces the installed build with the bundled one, and Uninstall works again once they match.

### Extension embedded in only one bundle path

macOS 26+ expects the extension in `Contents/Extensions/` while the legacy path is `Contents/Library/SystemExtensions/`. If only one path exists, `sysextd` can silently fail. Rebuild and run `make validate-extension-layout`.

### No avatar model loaded

If the VRM file selected in the Avatar section is missing or unreadable, the preview shows the reason and the virtual camera keeps sending fallback frames; it does not crash. Add a VRM in the Avatar section via **Choose VRM File…** — free models at [VRoid Hub](https://hub.vroid.com) — or click **Use Default** for the bundled avatar.

## Related Documentation

- `docs/DOCUMENTATION_STYLE_GUIDE.md` — style guide for contributing documentation
- `CLAUDE.md` — contributor and agent notes covering build workflow and platform quirks (Vision framework behavior, VRM orientation, SwiftUI macOS gotchas)
- `ParvitarExtension.mobileconfig` — MDM deployment policy for the camera extension

## License

Released under the MIT license — see [LICENSE](LICENSE). Copyright (c) 2026 Paul Robello.
