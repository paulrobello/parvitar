// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreVideo
import Foundation
import os
import RealityKit
import simd
import VRMRealityKit

/// Errors that can occur when loading a VRM model.
enum VRMLoadError: LocalizedError {
    case fileUnreadable(String, String)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case let .fileUnreadable(name, reason): "Cannot read \(name): \(reason)"
        case let .parseFailed(msg): "Failed to parse VRM: \(msg)"
        }
    }
}

/// Renders a VRM avatar driven by face tracking blendshape data.
///
/// Uses RealityKit for VRM 0.x and 1.0 models.
/// Maps ARKit-compatible blendshapes from the tracker to VRM blend shape presets,
/// and applies head rotation to the humanoid skeleton.
@MainActor
final class VRMAvatarRenderer: AvatarRenderer {
    private struct ArmIKRigPose {
        var upperRestOrientation: simd_quatf
        var lowerRestOrientation: simd_quatf
        var handRestOrientation: simd_quatf
        var palmInHand: simd_quatf?
        var upperRestDirectionInParent: SIMD3<Float>
        var lowerRestDirectionInParent: SIMD3<Float>
        var upperLength: Float
        var lowerLength: Float
    }

    private struct ArmIKConfig {
        var hand: HandData
        var isLeft: Bool
        var rigPose: ArmIKRigPose?
        var upperBone: HumanoidBone
        var lowerBone: HumanoidBone
        var handBone: HumanoidBone
    }

    let name = "VRM Avatar Renderer"
    private(set) var isReady = false
    var outputSize: (width: Double, height: Double) {
        (Double(offscreenRenderer?.width ?? ParvitarConstants.defaultWidth),
         Double(offscreenRenderer?.height ?? ParvitarConstants.defaultHeight))
    }

    private let logger = Logger(
        subsystem: ParvitarConstants.logSubsystem,
        category: "VRMAvatarRenderer"
    )

    private var offscreenRenderer: OffscreenRenderer?
    private(set) var vrmNode: VRMEntity?
    private var latestData = BlendshapeData.empty
    private var lastFrameTime: TimeInterval?
    private var loadGeneration = 0
    private var usesEyeBones = false
    private var restHeadRotations: [HumanoidBone: simd_quatf] = [:]

    /// Whether to mirror horizontal movements (yaw, roll).
    var mirrorMode = true

    /// Head rotation sensitivity multiplier (default 2.5).
    var headSensitivity: Float = 2.5

    /// Background rendering mode.
    var backgroundMode: BackgroundMode = .solidColor
    /// Solid background color.
    var backgroundColor: NSColor = .black
    /// Custom background image URL.
    var backgroundImageURL: URL?

    // MARK: - Camera Controls

    /// Camera zoom multiplier (1.0 = auto-fit, <1 = closer, >1 = farther).
    var cameraZoom: Float = 1.0
    /// Camera orbit angle in radians around the model (0 = front).
    var cameraOrbit: Float = 0.0
    /// Camera vertical offset as fraction of model height (0 = auto).
    var cameraHeightOffset: Float = 0.0
    /// Reference to the camera node for live updates.
    private var cameraNode: Entity?
    /// Base model height used for camera positioning.
    private var modelHeight: Float = 1.5
    /// Base look-at Y coordinate.
    private var baseLookAtY: Float = 1.0
    /// Rest model position for additive head-translation offsets.
    private var baseModelPosition = SIMD3<Float>.zero

    // MARK: - Emotes

    /// Active emotes with their remaining intensity (fades from 1.0 → 0.0).
    private var activeEmotes: [ExpressionPreset: Float] = [:]
    /// Duration in seconds for an emote to fully fade out.
    private let emoteFadeDuration: Float = 1.5
    /// Duration in seconds the emote stays at peak before fading.
    private let emoteHoldDuration: Float = 0.5
    /// Tracks time since each emote was triggered.
    private var emoteTriggerTimes: [ExpressionPreset: TimeInterval] = [:]

    // MARK: - Hand IK

    /// Enables approximate hand-to-arm IK on the VRM humanoid.
    var isHandIKEnabled = true
    /// Blend factor for actively tracked IK targets.
    private let ikBlendFactor: Float = 0.28
    /// Blend factor when easing back to the rest pose.
    private let ikRelaxBlendFactor: Float = 0.14
    /// Wrist confidence required before driving IK.
    private let ikMinimumWristConfidence: Float = 0.2
    private var leftArmRigPose: ArmIKRigPose?
    private var rightArmRigPose: ArmIKRigPose?

    /// Triggers an emote that plays at full intensity then fades out.
    func triggerEmote(_ preset: ExpressionPreset) {
        activeEmotes[preset] = 1.0
        emoteTriggerTimes[preset] = CACurrentMediaTime()
    }

    // MARK: - AvatarRenderer Protocol

    func loadModel(from url: URL) async throws {
        logger.info("Loading VRM model: \(url.lastPathComponent)")

        loadGeneration += 1
        let generation = loadGeneration
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            logger.error("Cannot read VRM file: \(error.localizedDescription)")
            throw VRMLoadError.fileUnreadable(url.lastPathComponent, error.localizedDescription)
        }

        let node: VRMEntity
        do {
            let loader = try VRMEntityLoader(
                withData: data, rootDirectory: url.deletingLastPathComponent(),
                outputColorSpace: .sRGB, compensatesToneMapping: false, preparesFirstPerson: false
            )
            node = try await loader.loadEntity()
        } catch {
            throw VRMLoadError.parseFailed(error.localizedDescription)
        }
        try Task.checkCancellation()
        guard generation == loadGeneration else { throw CancellationError() }

        node.isAutomaticUpdateEnabled = false
        if node.frontDirection.z < 0 {
            node.orientation = simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0))
        }
        let root = Entity()
        root.addChild(node)
        let camera = Entity()
        var component = PerspectiveCameraComponent(near: 0.01, far: 100, fieldOfViewInDegrees: 30)
        component.fieldOfViewOrientation = .vertical
        camera.components.set(component)
        let renderer = try OffscreenRenderer(content: root, camera: camera)

        vrmNode = node
        cameraNode = camera
        offscreenRenderer = renderer
        lastFrameTime = nil
        baseModelPosition = node.position
        usesEyeBones = switch node.vrm {
        case let .v0(model): model.firstPerson?.lookAtTypeName == .bone
        case let .v1(model): model.lookAt != nil && model.lookAt?.type != .expression
        }
        restHeadRotations.removeAll()
        for bone: HumanoidBone in [.head, .neck] {
            restHeadRotations[bone] = node.entity(for: bone)?.orientation(relativeTo: nil)
        }
        setupScene(root, model: node)
        captureArmRigPoses(node)
        updateBackground()

        isReady = true
        logger.info("VRM model loaded — node: \(node.name)")
    }

    func updateBlendshapes(_ data: BlendshapeData) {
        latestData = data
    }

    func updatePose() {
        guard let vrmNode else { return }
        applyBlendshapes(to: vrmNode, from: latestData)
        applyHeadRotation(to: vrmNode, from: latestData)
        applyHeadTranslation(to: vrmNode, from: latestData)
        applyHandArmIK(to: vrmNode, from: latestData)
    }

    func renderFrame() -> CVPixelBuffer? {
        guard isReady, let vrmNode, let offscreenRenderer else { return nil }
        updatePose()

        let now = CACurrentMediaTime()
        let deltaTime = min(now - (lastFrameTime ?? now), 0.1)
        lastFrameTime = now
        vrmNode.invalidateSkinPose()
        vrmNode.update(deltaTime: deltaTime)
        return offscreenRenderer.render(deltaTime: deltaTime)
    }

    func cleanup() {
        loadGeneration += 1
        offscreenRenderer = nil
        vrmNode = nil
        cameraNode = nil
        leftArmRigPose = nil
        rightArmRigPose = nil
        isReady = false
        logger.info("VRM renderer cleaned up")
    }

    // MARK: - Arm Pose

    private func aim(_ joint: Entity, toward direction: SIMD3<Float>, end: Entity) {
        let segment = end.position(relativeTo: nil) - joint.position(relativeTo: nil)
        guard simd_length_squared(segment) > 1e-8 else { return }
        let delta = simd_quatf(from: simd_normalize(segment), to: simd_normalize(direction))
        joint.setOrientation(delta * joint.orientation(relativeTo: nil), relativeTo: nil)
    }

    /// Captures arm rest-pose data used by the runtime IK solver.
    private func captureArmRigPoses(_ node: VRMEntity) {
        leftArmRigPose = captureArmRigPose(
            node,
            upperBone: .leftUpperArm,
            lowerBone: .leftLowerArm,
            handBone: .leftHand
        )
        rightArmRigPose = captureArmRigPose(
            node,
            upperBone: .rightUpperArm,
            lowerBone: .rightLowerArm,
            handBone: .rightHand
        )
    }

    private func captureArmRigPose(
        _ node: VRMEntity,
        upperBone: HumanoidBone,
        lowerBone: HumanoidBone,
        handBone: HumanoidBone
    ) -> ArmIKRigPose? {
        guard let upper = node.entity(for: upperBone),
              let lower = node.entity(for: lowerBone),
              let hand = node.entity(for: handBone),
              let upperParent = upper.parent,
              let lowerParent = lower.parent
        else {
            return nil
        }

        // A VRM 1.0 T-pose can have rotated joint axes. Aim the actual segments in the aligned scene.
        let isLeft = handBone == .leftHand
        let side: Float = isLeft ? 1 : -1
        let down = SIMD3<Float>(side * sin(.pi / 8), -cos(.pi / 8), 0)
        aim(upper, toward: down, end: lower)
        aim(lower, toward: down + SIMD3(0, 0, tan(.pi / 12)), end: hand)

        let upperWorld = upper.position(relativeTo: nil)
        let lowerWorld = lower.position(relativeTo: nil)
        let handWorld = hand.position(relativeTo: nil)

        let upperInParent = upperParent.convert(position: upperWorld, from: nil)
        let lowerInUpperParent = upperParent.convert(position: lowerWorld, from: nil)
        let lowerInParent = lowerParent.convert(position: lowerWorld, from: nil)
        let handInLowerParent = lowerParent.convert(position: handWorld, from: nil)

        let upperDirection = VRMHandIKMath.normalizeSafe(
            lowerInUpperParent - upperInParent,
            fallback: SIMD3<Float>(0, -1, 0)
        )
        let lowerDirection = VRMHandIKMath.normalizeSafe(
            handInLowerParent - lowerInParent,
            fallback: SIMD3<Float>(0, -1, 0)
        )

        var palmInHand: simd_quatf?
        if let index = node.entity(for: isLeft ? .leftIndexProximal : .rightIndexProximal),
           let little = node.entity(for: isLeft ? .leftLittleProximal : .rightLittleProximal) {
            palmInHand = palmFrame(index: index.position(relativeTo: hand), little: little.position(relativeTo: hand))
        }

        return ArmIKRigPose(
            upperRestOrientation: upper.orientation,
            lowerRestOrientation: lower.orientation,
            handRestOrientation: hand.orientation,
            palmInHand: palmInHand,
            upperRestDirectionInParent: upperDirection,
            lowerRestDirectionInParent: lowerDirection,
            upperLength: max(0.001, simd_length(lowerWorld - upperWorld)),
            lowerLength: max(0.001, simd_length(handWorld - lowerWorld))
        )
    }

    private func applyHandArmIK(to node: VRMEntity, from data: BlendshapeData) {
        guard let left = node.entity(for: .leftUpperArm), let right = node.entity(for: .rightUpperArm) else { return }
        let center = (left.position(relativeTo: nil) + right.position(relativeTo: nil)) * 0.5

        let leftConfig = ArmIKConfig(
            hand: mirrorMode ? data.rightHand : data.leftHand,
            isLeft: true,
            rigPose: leftArmRigPose,
            upperBone: .leftUpperArm,
            lowerBone: .leftLowerArm,
            handBone: .leftHand
        )
        let rightConfig = ArmIKConfig(
            hand: mirrorMode ? data.leftHand : data.rightHand,
            isLeft: false,
            rigPose: rightArmRigPose,
            upperBone: .rightUpperArm,
            lowerBone: .rightLowerArm,
            handBone: .rightHand
        )
        applyArmIK(on: node, config: leftConfig, center: center, faceBounds: data.faceBounds)
        applyArmIK(on: node, config: rightConfig, center: center, faceBounds: data.faceBounds)
    }

    private func applyArmIK(
        on node: VRMEntity,
        config: ArmIKConfig,
        center: SIMD3<Float>,
        faceBounds: SIMD4<Float>
    ) {
        guard let rigPose = config.rigPose,
              let upper = node.entity(for: config.upperBone),
              let lower = node.entity(for: config.lowerBone),
              let handNode = node.entity(for: config.handBone),
              let upperParent = upper.parent,
              let lowerParent = lower.parent
        else {
            return
        }

        let hand = config.hand
        let wrist = hand[.wrist]
        let wristConfidence = hand.confidence(for: .wrist)
        guard isHandIKEnabled, hand.isDetected, wrist != .zero, wristConfidence >= ikMinimumWristConfidence else {
            relaxArm(upper: upper, lower: lower, hand: handNode, rigPose: rigPose)
            return
        }

        let shoulderWorld = upper.position(relativeTo: nil)
        let target = VRMHandIKMath.wristTarget(
            wrist: wrist,
            shoulderCenter: center,
            modelHeight: modelHeight,
            mirrorMode: mirrorMode,
            palmSpan: resolvePalmSpan(hand),
            faceBounds: faceBounds
        )
        // Keep the elbow down and to its own side while allowing the wrist to cross the torso.
        guard let chain = VRMHandIKMath.solveTwoBone(
            shoulder: shoulderWorld,
            target: target,
            upperLength: rigPose.upperLength,
            lowerLength: rigPose.lowerLength,
            bendSign: 1,
            pole: SIMD3(config.isLeft ? 0.55 : -0.55, -1, 0)
        ) else {
            relaxArm(upper: upper, lower: lower, hand: handNode, rigPose: rigPose)
            return
        }

        let upperPositionInParent = upperParent.convert(position: shoulderWorld, from: nil)
        let elbowInUpperParent = upperParent.convert(position: chain.elbow, from: nil)
        let upperDesiredDirection = VRMHandIKMath.normalizeSafe(
            elbowInUpperParent - upperPositionInParent,
            fallback: rigPose.upperRestDirectionInParent
        )
        let upperTargetOrientation = orientation(
            fromRest: rigPose.upperRestOrientation,
            restDirectionInParent: rigPose.upperRestDirectionInParent,
            desiredDirectionInParent: upperDesiredDirection
        )

        let blendedUpper = simd_slerp(upper.orientation, upperTargetOrientation, ikBlendFactor)
        upper.orientation = blendedUpper

        // Recompute lower-arm direction after upper-arm has moved so the solve stays in the
        // correct parent frame and does not drift behind the torso.
        let lowerWorld = lower.position(relativeTo: nil)
        let lowerPositionInParent = lowerParent.convert(position: lowerWorld, from: nil)
        let wristInLowerParent = lowerParent.convert(position: chain.wrist, from: nil)
        let lowerDesiredDirection = VRMHandIKMath.normalizeSafe(
            wristInLowerParent - lowerPositionInParent,
            fallback: rigPose.lowerRestDirectionInParent
        )
        let lowerTargetOrientation = orientation(
            fromRest: rigPose.lowerRestOrientation,
            restDirectionInParent: rigPose.lowerRestDirectionInParent,
            desiredDirectionInParent: lowerDesiredDirection
        )
        lower.orientation = simd_slerp(lower.orientation, lowerTargetOrientation, ikBlendFactor)
        handNode.orientation = simd_slerp(
            handNode.orientation,
            handOrientationTarget(for: hand, joint: handNode, rig: rigPose),
            ikBlendFactor * 0.8
        )
    }

    private func relaxArm(
        upper: Entity,
        lower: Entity,
        hand: Entity,
        rigPose: ArmIKRigPose
    ) {
        upper.orientation = simd_slerp(upper.orientation, rigPose.upperRestOrientation, ikRelaxBlendFactor)
        lower.orientation = simd_slerp(lower.orientation, rigPose.lowerRestOrientation, ikRelaxBlendFactor)
        hand.orientation = simd_slerp(hand.orientation, rigPose.handRestOrientation, ikRelaxBlendFactor)
    }

    private func orientation(
        fromRest restOrientation: simd_quatf,
        restDirectionInParent: SIMD3<Float>,
        desiredDirectionInParent: SIMD3<Float>
    ) -> simd_quatf {
        let restDirection = VRMHandIKMath.normalizeSafe(
            restDirectionInParent,
            fallback: SIMD3<Float>(0, -1, 0)
        )
        let desiredDirection = VRMHandIKMath.normalizeSafe(
            desiredDirectionInParent,
            fallback: restDirection
        )

        let delta = simd_quatf(from: restDirection, to: desiredDirection)
        return simd_normalize(delta * restOrientation)
    }

    private func resolvePalmSpan(_ hand: HandData) -> Float {
        let indexMCP = hand[.indexMCP]
        let littleMCP = hand[.littleMCP]
        if indexMCP != .zero, littleMCP != .zero {
            return simd_length(indexMCP - littleMCP)
        }

        let indexTip = hand[.indexTip]
        let littleTip = hand[.littleTip]
        if indexTip != .zero, littleTip != .zero {
            return simd_length(indexTip - littleTip)
        }

        return 0.08
    }

    private func palmFrame(index: SIMD3<Float>, little: SIMD3<Float>) -> simd_quatf? {
        let along = index + little
        let across = index - little
        guard simd_length_squared(along) > 1e-6, simd_length_squared(across) > 1e-6 else { return nil }
        let y = simd_normalize(along)
        let normal = simd_cross(simd_normalize(across), y)
        guard simd_length_squared(normal) > 0.04 else { return nil }
        let z = simd_normalize(normal)
        return simd_quatf(simd_float3x3(columns: (simd_cross(y, z), y, z)))
    }

    private func handOrientationTarget(for hand: HandData, joint: Entity, rig: ArmIKRigPose) -> simd_quatf {
        guard let palm = rig.palmInHand, let parent = joint.parent,
              hand[.indexMCP] != .zero, hand[.littleMCP] != .zero else { return rig.handRestOrientation }

        func relative(_ finger: HandJoint) -> SIMD3<Float> {
            let offset = hand[finger] - hand[.wrist]
            return SIMD3(offset.x * (mirrorMode ? -0.68 : 0.68), offset.y * 0.38, 0)
        }
        guard let target = palmFrame(index: relative(.indexMCP), little: relative(.littleMCP)) else {
            return rig.handRestOrientation
        }
        return parent.orientation(relativeTo: nil).inverse * target * palm.inverse
    }

    // MARK: - Scene Setup

    private func setupScene(_ root: Entity, model: VRMEntity) {
        let bounds = model.visualBounds(relativeTo: nil)
        let height = bounds.extents.y
        modelHeight = height.isFinite && height > 0.01 ? height : 1.5
        baseLookAtY = (bounds.min.y.isFinite ? bounds.min.y : 0) + modelHeight * 0.75
        updateCamera()

        let target = SIMD3<Float>(0, baseLookAtY, 0)
        for (position, intensity): (SIMD3<Float>, Float) in [
            (SIMD3(0.7, 1.4, 0.7), 1600),
            (SIMD3(-0.7, 1.0, 0.35), 600)
        ] {
            let light = DirectionalLight()
            light.light.intensity = intensity
            root.addChild(light)
            light.look(at: target, from: position * modelHeight, relativeTo: nil)
        }
    }

    // MARK: - Camera Control

    /// Repositions the camera based on zoom, orbit, and height offset.
    func updateCamera() {
        guard let cameraNode else { return }

        let distance = modelHeight * 0.55 * cameraZoom
        let lookAtY = baseLookAtY + cameraHeightOffset * modelHeight

        // Orbit: camera position on a circle around the model at the given distance
        let camX = distance * sin(cameraOrbit)
        let camZ = distance * cos(cameraOrbit)
        let camY = lookAtY + modelHeight * 0.03

        cameraNode.look(at: SIMD3(0, lookAtY - modelHeight * 0.02, 0),
                        from: SIMD3(camX, camY, camZ), relativeTo: nil)
    }

    /// Resets camera to default position.
    func resetCamera() {
        cameraZoom = 1.2
        cameraOrbit = 0.0
        cameraHeightOffset = 0.0
        updateCamera()
    }

    /// Updates the scene background based on the current background settings.
    func updateBackground() {
        guard let offscreenRenderer else { return }
        var color = backgroundColor
        var image: CGImage?
        switch backgroundMode {
        case .solidColor:
            break
        case .customImage:
            if let url = backgroundImageURL {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                if image == nil {
                    logger.warning("Failed to load background image: \(url.lastPathComponent)")
                }
            }
        case .greenScreen:
            color = NSColor(red: 0, green: 1, blue: 0, alpha: 1)
        case .transparent:
            color = .clear
        }
        offscreenRenderer.setBackground(color: color, image: image)
    }

    // MARK: - Blendshape Mapping (ARKit → VRM)

    /// Maps our 52 ARKit-compatible blendshapes to VRM's ~16 blend shape presets.
    ///
    /// VRM presets are coarser than ARKit — we combine multiple ARKit shapes
    /// into each VRM preset for natural-looking expressions.
    private func applyBlendshapes(to node: VRMEntity, from data: BlendshapeData) {
        guard let instance = node.instance else { return }
        var weights = expressionWeights(from: data)
        if usesEyeBones {
            // VRMKit takes degrees relative to the head, positive toward the avatar's left and up.
            let yaw = weights[.preset(.lookLeft), default: 0] - weights[.preset(.lookRight), default: 0]
            let pitch = weights[.preset(.lookUp), default: 0] - weights[.preset(.lookDown), default: 0]
            instance.lookAtTarget = data.isFaceDetected ? .angles(yaw: yaw * 30, pitch: pitch * 30) : nil
            for preset: ExpressionPreset in [.lookLeft, .lookRight, .lookUp, .lookDown] {
                weights[.preset(preset)] = 0
            }
        }
        instance.setExpressions(weights)
    }

    func expressionWeights(from data: BlendshapeData) -> [ExpressionKey: Float] {
        var weights: [ExpressionKey: Float] = [:]
        for preset in ExpressionPreset.allCases {
            weights[.preset(preset)] = 0
        }
        if data.isFaceDetected || data[.jawOpen] > 0 || data[.eyeBlinkLeft] > 0 || data[.eyeBlinkRight] > 0 {
            applyTrackedExpressions(from: data, to: &weights)
        } else {
            weights[.preset(.neutral)] = 1
        }
        updateEmotes()
        for (preset, intensity) in activeEmotes {
            weights[.preset(preset)] = intensity
        }
        applyGestureOverrides(to: &weights, gestures: data.gestures)
        return weights
    }

    private func applyTrackedExpressions(from data: BlendshapeData, to weights: inout [ExpressionKey: Float]) {
        // --- Blink ---
        let blinkL = data[.eyeBlinkLeft]
        let blinkR = data[.eyeBlinkRight]

        if let instance = vrmNode?.instance,
           instance.expressionHandle(for: .preset(.blinkLeft)) != nil,
           instance.expressionHandle(for: .preset(.blinkRight)) != nil {
            weights[.preset(.blinkLeft)] = mirrorMode ? blinkR : blinkL
            weights[.preset(.blinkRight)] = mirrorMode ? blinkL : blinkR
        } else {
            weights[.preset(.blink)] = max(blinkL, blinkR)
        }

        // --- Joy (smile) ---
        let smileL = data[.mouthSmileLeft]
        let smileR = data[.mouthSmileRight]
        let joy = (smileL + smileR) / 2.0
        weights[.preset(.happy)] = joy

        // --- Angry (brow down + squint) ---
        let browDownL = data[.browDownLeft]
        let browDownR = data[.browDownRight]
        let squintL = data[.eyeSquintLeft]
        let squintR = data[.eyeSquintRight]
        let angry = ((browDownL + browDownR) / 2.0 * 0.7) + ((squintL + squintR) / 2.0 * 0.3)
        weights[.preset(.angry)] = angry

        // --- Sorrow (frown + brow inner up) ---
        let frownL = data[.mouthFrownLeft]
        let frownR = data[.mouthFrownRight]
        let browInnerUp = data[.browInnerUp]
        let sorrow = ((frownL + frownR) / 2.0 * 0.6) + (browInnerUp * 0.4)
        weights[.preset(.sad)] = sorrow

        // --- Fun (brow up + wide eyes) ---
        let browOuterUpL = data[.browOuterUpLeft]
        let browOuterUpR = data[.browOuterUpRight]
        let eyeWideL = data[.eyeWideLeft]
        let eyeWideR = data[.eyeWideRight]
        let fun = ((browOuterUpL + browOuterUpR) / 2.0 * 0.5) + ((eyeWideL + eyeWideR) / 2.0 * 0.5)
        weights[.preset(.relaxed)] = fun

        // --- Visemes (mouth shapes for speech) ---
        let jawOpen = data[.jawOpen]
        let mouthPucker = data[.mouthPucker]
        let mouthFunnel = data[.mouthFunnel]

        // "A" — wide open mouth
        weights[.preset(.aa)] = jawOpen * (1.0 - mouthPucker)

        // "I" — slight open with smile
        let visemeI = min(1.0, jawOpen * 0.3 + joy * 0.5)
        weights[.preset(.ih)] = visemeI

        // "U" — pursed lips
        weights[.preset(.ou)] = mouthPucker

        // "E" — slight open, lips spread
        let visemeE = min(1.0, jawOpen * 0.4 + joy * 0.3)
        weights[.preset(.ee)] = visemeE

        // "O" — round open mouth
        weights[.preset(.oh)] = mouthFunnel

        // --- Eye Gaze ---
        let lookUpL = data[.eyeLookUpLeft]
        let lookUpR = data[.eyeLookUpRight]
        let lookDownL = data[.eyeLookDownLeft]
        let lookDownR = data[.eyeLookDownRight]
        let lookInL = data[.eyeLookInLeft]
        let lookOutL = data[.eyeLookOutLeft]
        let lookInR = data[.eyeLookInRight]
        let lookOutR = data[.eyeLookOutRight]

        weights[.preset(.lookUp)] = (lookUpL + lookUpR) / 2.0
        weights[.preset(.lookDown)] = (lookDownL + lookDownR) / 2.0
        // VisionTracker maps positive image X to eyeLookInLeft and eyeLookOutRight.
        let positiveX = (lookInL + lookOutR) / 2
        let negativeX = (lookOutL + lookInR) / 2
        weights[.preset(.lookLeft)] = mirrorMode ? negativeX : positiveX
        weights[.preset(.lookRight)] = mirrorMode ? positiveX : negativeX
    }

    private func applyGestureOverrides(to weights: inout [ExpressionKey: Float], gestures: Set<HandGesture>) {
        if gestures.contains(.thumbsUp) {
            weights[.preset(.happy)] = 0.95
        }
        if gestures.contains(.peace) {
            weights[.preset(.relaxed)] = 0.85
        }
        if gestures.contains(.point) {
            weights[.preset(.angry)] = 0.65
        }
        if gestures.contains(.openPalm) {
            weights[.preset(.relaxed)] = 0.35
        }
    }

    // MARK: - Head Rotation

    /// Applies head pose from tracking data to the VRM humanoid skeleton.
    ///
    /// Splits rotation between neck (30%) and head (70%).
    private func applyHeadRotation(to node: VRMEntity, from data: BlendshapeData) {
        let angles = data.isFaceDetected ? data.headRotation * headSensitivity : .zero
        let sign: Float = mirrorMode ? -1 : 1
        let limit: Float = .pi / 4.5
        func bounded(_ angle: Float) -> Float {
            min(limit, max(-limit, angle))
        }
        let x = simd_quatf(angle: bounded(angles.x), axis: SIMD3(1, 0, 0))
        let y = simd_quatf(angle: bounded(angles.y * sign), axis: SIMD3(0, 1, 0))
        let z = simd_quatf(angle: bounded(angles.z * sign * 0.6), axis: SIMD3(0, 0, 1))
        let turn = z * y * x

        // Absolute head rotation includes the neck's contribution, even with intermediate bones.
        if let neck = node.entity(for: .neck), let rest = restHeadRotations[.neck] {
            let share = simd_slerp(simd_quatf(real: 1, imag: .zero), turn, 0.3)
            neck.setOrientation(share * rest, relativeTo: nil)
        }
        if let head = node.entity(for: .head), let rest = restHeadRotations[.head] {
            head.setOrientation(turn * rest, relativeTo: nil)
        }
    }

    /// Applies coarse head translation as subtle model-root parallax.
    private func applyHeadTranslation(to node: VRMEntity, from data: BlendshapeData) {
        guard data.isFaceDetected else {
            node.position = baseModelPosition
            return
        }

        var tx = data.headTranslation.x
        if mirrorMode {
            tx = -tx
        }

        let ty = data.headTranslation.y
        let tz = data.headTranslation.z

        node.position = baseModelPosition + SIMD3(tx * 0.28, ty * 0.22, -tz * 0.18) * modelHeight
    }

    // MARK: - Emote Fade

    /// Updates active emote intensities: holds at peak then fades to zero.
    private func updateEmotes() {
        let now = CACurrentMediaTime()
        for (preset, triggerTime) in emoteTriggerTimes {
            let elapsed = Float(now - triggerTime)
            if elapsed < emoteHoldDuration {
                // Hold at full intensity
                activeEmotes[preset] = 1.0
            } else {
                let fadeElapsed = elapsed - emoteHoldDuration
                let remaining = 1.0 - (fadeElapsed / emoteFadeDuration)
                if remaining <= 0 {
                    activeEmotes.removeValue(forKey: preset)
                    emoteTriggerTimes.removeValue(forKey: preset)
                } else {
                    // Ease-out fade
                    activeEmotes[preset] = remaining * remaining
                }
            }
        }
    }
}
