// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import SwiftUI

struct CalibrationPreviewOverlayState {
    let activePoint: ProceduralHandCalibrationPoint
    let completedPoints: Set<ProceduralHandCalibrationPoint>
    let progress: Double
    let secondsRemaining: TimeInterval
}

/// Live preview of the rendered avatar output with mouse-driven camera controls.
///
/// - **Drag horizontally**: orbit the camera around the model
/// - **Drag vertically**: adjust camera height
/// - **Scroll wheel**: zoom in/out
/// - **Double-click**: reset camera to default
struct PreviewView: View {
    @Environment(AppState.self) private var appState
    @Environment(PipelineManager.self) private var pipeline
    var calibrationOverlay: CalibrationPreviewOverlayState?

    var body: some View {
        ZStack {
            if pipeline.previewImage == nil {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.17, blue: 0.22), Color(red: 0.055, green: 0.075, blue: 0.11)],
                    startPoint: .top, endPoint: .bottom
                )
            } else {
                Color.black
            }

            if let image = pipeline.previewImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(appState.rendererType == .pixel && !appState.useRealCameraPassthrough ? .none : .medium)
                    .scaledToFit()
                    .allowsHitTesting(false)
            } else if pipeline.isRunning {
                runningPlaceholder
            } else {
                stoppedPlaceholder
            }

            if let calibrationOverlay {
                CalibrationPreviewOverlay(state: calibrationOverlay)
                    .allowsHitTesting(false)
            }

            if appState.showHandTrackingOverlay, pipeline.previewImage != nil {
                HandTrackingDebugOverlay(
                    data: appState.latestBlendshapes,
                    mirrored: appState.useMirrorMode && !appState.useRealCameraPassthrough,
                    referenceImageSize: pipeline.previewImage?.size
                )
                .allowsHitTesting(false)
            }

            // Transparent overlay that captures mouse events
            CameraControlOverlay(
                onDrag: { deltaX, deltaY in
                    // Horizontal drag → orbit (degrees)
                    let newOrbit = (appState.cameraOrbit + Double(deltaX) * 0.5)
                        .clamped(to: -180 ... 180)
                    appState.cameraOrbit = newOrbit
                    pipeline.setCameraOrbit(Float(newOrbit * .pi / 180.0))

                    // Vertical drag → height offset
                    let newHeight = (appState.cameraHeightOffset + Double(-deltaY) * 0.002)
                        .clamped(to: -0.5 ... 0.5)
                    appState.cameraHeightOffset = newHeight
                    pipeline.setCameraHeightOffset(Float(newHeight))
                },
                onScroll: { delta in
                    let newZoom = (appState.cameraZoom + Double(delta) * 0.05)
                        .clamped(to: 0.3 ... 3.0)
                    appState.cameraZoom = newZoom
                    pipeline.setCameraZoom(Float(newZoom))
                },
                onDoubleClick: {
                    appState.resetCamera()
                    pipeline.resetCamera()
                }
            )
        }
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .padding()
        .help("Drag to orbit/adjust height. Scroll to zoom. Double-click to reset.")
    }

    // MARK: - Placeholder Views

    @ViewBuilder private var runningPlaceholder: some View {
        if let error = pipeline.modelLoadError {
            previewMessage(icon: "exclamationmark.triangle.fill", tint: .orange,
                           title: "Avatar couldn’t load", detail: error)
        } else {
            ProgressView(pipeline.isModelLoading ? "Loading avatar…" : "Waiting for frames…")
                .controlSize(.large)
                .tint(.cyan)
        }
    }

    private var stoppedPlaceholder: some View {
        previewMessage(icon: "person.crop.rectangle", tint: .cyan,
                       title: "Preview paused", detail: "Choose Start to see your avatar here.")
    }

    private func previewMessage(icon: String, tint: Color, title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(tint)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.body)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding()
        .accessibilityElement(children: .combine)
    }
}

private struct HandTrackingDebugOverlay: View {
    let data: BlendshapeData
    let mirrored: Bool
    let referenceImageSize: CGSize?

    private static let fingerChains: [[HandJoint]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip],
        [.indexMCP, .middleMCP, .ringMCP, .littleMCP]
    ]

    var body: some View {
        GeometryReader { _ in
            Canvas { context, size in
                let drawRect = fittedRect(
                    containerSize: size,
                    imageSize: referenceImageSize
                )
                let faceRect = faceBoundsRect(data.faceBounds, in: drawRect)
                if data.isFaceDetected, faceRect.width > 1, faceRect.height > 1 {
                    var facePath = Path()
                    facePath.addRect(faceRect)
                    context.stroke(
                        facePath,
                        with: .color(.white.opacity(0.35)),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                    )
                }

                drawHand(
                    data.leftHand,
                    label: "L",
                    color: .cyan,
                    in: drawRect,
                    context: &context
                )
                drawHand(
                    data.rightHand,
                    label: "R",
                    color: .orange,
                    in: drawRect,
                    context: &context
                )
            }
        }
    }

    private func drawHand(
        _ hand: HandData,
        label: String,
        color: Color,
        in drawRect: CGRect,
        context: inout GraphicsContext
    ) {
        guard hand.isDetected else { return }

        for chain in Self.fingerChains {
            let points = chain.compactMap { joint -> CGPoint? in
                mapJoint(hand, joint: joint, in: drawRect)
            }
            guard points.count >= 2 else { continue }

            var path = Path()
            path.move(to: points[0])
            for point in points.dropFirst() {
                path.addLine(to: point)
            }
            context.stroke(
                path,
                with: .color(color.opacity(0.85)),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )
        }

        for joint in HandJoint.allCases {
            guard let point = mapJoint(hand, joint: joint, in: drawRect) else { continue }
            let confidence = hand.confidence(for: joint)
            let radius = CGFloat(max(2.0, min(4.5, 2.0 + confidence * 3.0)))
            let rect = CGRect(
                x: point.x - radius,
                y: point.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.92)))
        }

        if let wrist = mapJoint(hand, joint: .wrist, in: drawRect) {
            let textPoint = CGPoint(x: wrist.x + 6, y: wrist.y - 10)
            context.draw(
                Text(label)
                    .font(.caption2.bold())
                    .foregroundStyle(color),
                at: textPoint,
                anchor: .topLeading
            )
        }
    }

    private func mapJoint(
        _ hand: HandData,
        joint: HandJoint,
        in drawRect: CGRect
    ) -> CGPoint? {
        let point = hand[joint]
        let confidence = hand.confidence(for: joint)
        guard point != .zero, confidence > 0.1 else { return nil }

        let x = drawRect.minX + CGFloat(mirrored ? 1 - point.x : point.x) * drawRect.width
        let y = drawRect.maxY - CGFloat(point.y) * drawRect.height
        return CGPoint(x: x, y: y)
    }

    private func fittedRect(containerSize: CGSize, imageSize: CGSize?) -> CGRect {
        guard let imageSize,
              imageSize.width > 1,
              imageSize.height > 1,
              containerSize.width > 1,
              containerSize.height > 1
        else {
            return CGRect(origin: .zero, size: containerSize)
        }

        let imageAspect = imageSize.width / imageSize.height
        let containerAspect = containerSize.width / containerSize.height
        if imageAspect > containerAspect {
            let width = containerSize.width
            let height = width / imageAspect
            let y = (containerSize.height - height) * 0.5
            return CGRect(x: 0, y: y, width: width, height: height)
        }

        let height = containerSize.height
        let width = height * imageAspect
        let x = (containerSize.width - width) * 0.5
        return CGRect(x: x, y: 0, width: width, height: height)
    }

    private func faceBoundsRect(_ bounds: SIMD4<Float>, in drawRect: CGRect) -> CGRect {
        guard bounds.z > 0.0001, bounds.w > 0.0001 else {
            return .zero
        }

        let x = drawRect.minX + CGFloat(mirrored ? 1 - bounds.x - bounds.z : bounds.x) * drawRect.width
        let yTop = drawRect.maxY - CGFloat(bounds.y + bounds.w) * drawRect.height
        let width = CGFloat(bounds.z) * drawRect.width
        let height = CGFloat(bounds.w) * drawRect.height
        return CGRect(x: x, y: yTop, width: width, height: height)
    }
}

private struct CalibrationPreviewOverlay: View {
    let state: CalibrationPreviewOverlayState

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let unit = side * 0.23
            let ringRadius = side * 0.085

            ZStack(alignment: .top) {
                Canvas { context, _ in
                    let headRect = CGRect(
                        x: center.x - unit,
                        y: center.y - unit,
                        width: unit * 2,
                        height: unit * 2
                    )
                    context.stroke(
                        Path(ellipseIn: headRect),
                        with: .color(.white.opacity(0.26)),
                        style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                    )

                    for point in CalibrationArcadeSession.orderedPoints {
                        let target = Self.boardPosition(
                            for: CalibrationArcadeSession.relativeTargetPosition(for: point),
                            center: center,
                            unit: unit
                        )
                        let ringRect = CGRect(
                            x: target.x - ringRadius,
                            y: target.y - ringRadius,
                            width: ringRadius * 2,
                            height: ringRadius * 2
                        )

                        context.stroke(
                            Path(ellipseIn: ringRect),
                            with: .color(ringColor(for: point)),
                            style: StrokeStyle(lineWidth: point == state.activePoint ? 4 : 2.5)
                        )

                        if point == state.activePoint {
                            var arc = Path()
                            arc.addArc(
                                center: target,
                                radius: ringRadius + 8,
                                startAngle: .degrees(-90),
                                endAngle: .degrees(-90 + 360 * state.progress),
                                clockwise: false
                            )
                            context.stroke(
                                arc,
                                with: .color(.white.opacity(0.92)),
                                style: StrokeStyle(lineWidth: 4, lineCap: .round)
                            )
                        }
                    }
                }

                VStack(spacing: 6) {
                    Text("Move Hand to \(state.activePoint.rawValue)")
                        .font(.headline.weight(.semibold))
                    Text(String(format: "Auto-capturing in %.1fs", state.secondsRemaining))
                        .font(.caption.monospacedDigit())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 10))
                .padding(.top, 18)
            }
        }
    }

    private func ringColor(for point: ProceduralHandCalibrationPoint) -> Color {
        if state.completedPoints.contains(point) {
            return .green
        }
        if point == state.activePoint {
            return .orange
        }
        return .white.opacity(0.30)
    }

    private static func boardPosition(for relative: CGPoint, center: CGPoint, unit: CGFloat) -> CGPoint {
        CGPoint(
            x: center.x + relative.x * unit,
            y: center.y - relative.y * unit
        )
    }
}

// MARK: - Camera Control Overlay

/// NSViewRepresentable that captures mouse drag and scroll events for camera control.
private struct CameraControlOverlay: NSViewRepresentable {
    let onDrag: (_ deltaX: CGFloat, _ deltaY: CGFloat) -> Void
    let onScroll: (_ delta: CGFloat) -> Void
    let onDoubleClick: () -> Void

    func makeNSView(context _: Context) -> CameraControlNSView {
        let view = CameraControlNSView()
        view.onDrag = onDrag
        view.onScroll = onScroll
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: CameraControlNSView, context _: Context) {
        nsView.onDrag = onDrag
        nsView.onScroll = onScroll
        nsView.onDoubleClick = onDoubleClick
    }
}

/// NSView that handles mouse drag, scroll wheel, and double-click for camera control.
private final class CameraControlNSView: NSView {
    var onDrag: ((_ deltaX: CGFloat, _ deltaY: CGFloat) -> Void)?
    var onScroll: ((_ delta: CGFloat) -> Void)?
    var onDoubleClick: (() -> Void)?

    private var isDragging = false
    private var lastDragPoint: NSPoint = .zero

    override var acceptsFirstResponder: Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        isDragging = true
        lastDragPoint = convert(event.locationInWindow, from: nil)
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        let currentPoint = convert(event.locationInWindow, from: nil)
        let deltaX = currentPoint.x - lastDragPoint.x
        let deltaY = currentPoint.y - lastDragPoint.y
        lastDragPoint = currentPoint
        onDrag?(deltaX, deltaY)
    }

    override func mouseUp(with _: NSEvent) {
        if isDragging {
            isDragging = false
            NSCursor.pop()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        if abs(delta) > 0.01 {
            // Negate so scroll-up = zoom in (closer)
            onScroll?(-delta)
        }
    }

    override func cursorUpdate(with _: NSEvent) {
        if !isDragging {
            NSCursor.openHand.set()
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

// MARK: - Comparable Clamping

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
