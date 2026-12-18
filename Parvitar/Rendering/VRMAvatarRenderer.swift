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

    private struct ArmChainScoreContext {
        var preferredSign: Float
        var shoulder: SIMD3<Float>
        var target: SIMD3<Float>
        var toCamera: SIMD3<Float>
        var isLeft: Bool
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
    private var vrmNode: VRMEntity?
    private var latestData = BlendshapeData.empty
    private var lastFrameTime: TimeInterval?
    private var loadGeneration = 0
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
        restHeadRotations.removeAll()
        for bone: HumanoidBone in [.head, .neck] {
            restHeadRotations[bone] = node.entity(for: bone)?.orientation
        }
        setupScene(root, model: node)
        poseArmsDown(node)
        captureArmRigPoses(node)
        updateBackground()

        isReady = true
        logger.info("VRM model loaded — node: \(node.name)")
    }

    func updateBlendshapes(_ data: BlendshapeData) {
        latestData = data
    }

    func renderFrame() -> CVPixelBuffer? {
        guard isReady, let vrmNode, let offscreenRenderer else { return nil }

        applyBlendshapes(to: vrmNode, from: latestData)
        applyHeadRotation(to: vrmNode, from: latestData)
        applyHeadTranslation(to: vrmNode, from: latestData)
        applyHandArmIK(to: vrmNode, from: latestData)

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

    /// Rotates the arms down from T-pose to a natural resting position.
    private func poseArmsDown(_ node: VRMEntity) {
        let armAngle: Float = 65 * .pi / 180
        let elbowBend: Float = 15 * .pi / 180
        let facing: Float = node.frontDirection.z < 0 ? 1 : -1
        for (bone, rotation): (HumanoidBone, simd_quatf) in [
            (.leftUpperArm, simd_quatf(angle: armAngle * facing, axis: SIMD3(0, 0, 1))),
            (.rightUpperArm, simd_quatf(angle: -armAngle * facing, axis: SIMD3(0, 0, 1))),
            (.leftLowerArm, simd_quatf(angle: elbowBend, axis: SIMD3(0, 1, 0))),
            (.rightLowerArm, simd_quatf(angle: -elbowBend, axis: SIMD3(0, 1, 0)))
        ] {
            guard let joint = node.entity(for: bone) else { continue }
            joint.orientation = rotation * joint.orientation
        }

        logger.debug("Arms posed down from T-pose")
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

        return ArmIKRigPose(
            upperRestOrientation: upper.orientation,
            lowerRestOrientation: lower.orientation,
            handRestOrientation: hand.orientation,
            upperRestDirectionInParent: upperDirection,
            lowerRestDirectionInParent: lowerDirection,
            upperLength: max(0.001, simd_length(lowerWorld - upperWorld)),
            lowerLength: max(0.001, simd_length(handWorld - lowerWorld))
        )
    }

    private func applyHandArmIK(to node: VRMEntity, from data: BlendshapeData) {
        guard isHandIKEnabled else { return }

        let leftConfig = ArmIKConfig(
            hand: data.leftHand,
            isLeft: true,
            rigPose: leftArmRigPose,
            upperBone: .leftUpperArm,
            lowerBone: .leftLowerArm,
            handBone: .leftHand
        )
        let rightConfig = ArmIKConfig(
            hand: data.rightHand,
            isLeft: false,
            rigPose: rightArmRigPose,
            upperBone: .rightUpperArm,
            lowerBone: .rightLowerArm,
            handBone: .rightHand
        )
        applyArmIK(on: node, config: leftConfig)
        applyArmIK(on: node, config: rightConfig)
    }

    private func applyArmIK(
        on node: VRMEntity,
        config: ArmIKConfig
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
        guard hand.isDetected, wrist != .zero, wristConfidence >= ikMinimumWristConfidence else {
            relaxArm(upper: upper, lower: lower, hand: handNode, rigPose: rigPose)
            return
        }

        let shoulderWorld = upper.position(relativeTo: nil)
        let palmSpan = resolvePalmSpan(hand)
        let rawTarget = VRMHandIKMath.wristTarget(
            wrist: wrist,
            shoulderWorld: shoulderWorld,
            modelHeight: modelHeight,
            mirrorMode: mirrorMode,
            palmSpan: palmSpan
        )
        var target = correctedTargetFacingCamera(rawTarget, shoulderWorld: shoulderWorld)
        target = pushTargetOutwardFromTorso(
            target,
            shoulderWorld: shoulderWorld,
            isLeft: config.isLeft
        )
        target = enforceMinimumArmExtension(
            target,
            shoulderWorld: shoulderWorld,
            armSpan: rigPose.upperLength + rigPose.lowerLength,
            isLeft: config.isLeft
        )

        guard let chain = chooseBestArmChain(
            shoulder: shoulderWorld,
            target: target,
            upperLength: rigPose.upperLength,
            lowerLength: rigPose.lowerLength,
            isLeft: config.isLeft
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
            handOrientationTarget(for: hand, isLeft: config.isLeft, rest: rigPose.handRestOrientation),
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

        let dotValue = simd_dot(restDirection, desiredDirection)
        let delta = if dotValue < -0.999 {
            simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))
        } else {
            simd_quatf(from: restDirection, to: desiredDirection)
        }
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

    private func handOrientationTarget(
        for hand: HandData,
        isLeft: Bool,
        rest: simd_quatf
    ) -> simd_quatf {
        let indexMCP = hand[.indexMCP]
        let littleMCP = hand[.littleMCP]
        guard indexMCP != .zero, littleMCP != .zero else { return rest }

        let knuckleAxis = indexMCP - littleMCP
        let rawTwist = atan2(knuckleAxis.y, knuckleAxis.x)
        let twistAmount = VRMHandIKMath.clamp(rawTwist * 0.35, min: -0.7, max: 0.7)
        let sideSign: Float = isLeft ? 1.0 : -1.0
        let twist = simd_quatf(angle: twistAmount * sideSign, axis: SIMD3<Float>(0, 1, 0))
        return simd_normalize(rest * twist)
    }

    private func correctedTargetFacingCamera(
        _ target: SIMD3<Float>,
        shoulderWorld: SIMD3<Float>
    ) -> SIMD3<Float> {
        guard let cameraNode else { return target }

        let cameraWorld = cameraNode.position(relativeTo: nil)
        let toCamera = VRMHandIKMath.normalizeSafe(
            cameraWorld - shoulderWorld,
            fallback: SIMD3<Float>(0, 0, 1)
        )

        let shoulderToTarget = target - shoulderWorld
        let depth = simd_dot(shoulderToTarget, toCamera)
        // Some VRM rigs are authored with opposite arm-forward orientation relative
        // to the camera vector used above, so keep targets on the opposite half-space.
        if depth <= 0 {
            return target
        }

        let lateral = shoulderToTarget - toCamera * depth
        let minOppositeDepth = -modelHeight * 0.04
        return shoulderWorld + lateral + toCamera * minOppositeDepth
    }

    private func chooseBestArmChain(
        shoulder: SIMD3<Float>,
        target: SIMD3<Float>,
        upperLength: Float,
        lowerLength: Float,
        isLeft: Bool
    ) -> VRMHandIKMath.ChainSolution? {
        let preferredSign: Float = isLeft ? 1.0 : -1.0
        let poleZ: Float = mirrorMode ? -1.0 : 1.0
        let pole = SIMD3<Float>(0, 1, poleZ)

        var candidates: [(solution: VRMHandIKMath.ChainSolution, sign: Float)] = []
        for sign in [preferredSign, -preferredSign] {
            if let solution = VRMHandIKMath.solveTwoBone(
                shoulder: shoulder,
                target: target,
                upperLength: upperLength,
                lowerLength: lowerLength,
                bendSign: sign,
                pole: pole
            ) {
                candidates.append((solution, sign))
            }
        }
        guard !candidates.isEmpty else { return nil }
        guard let cameraNode else { return candidates.first?.solution }

        let cameraWorld = cameraNode.position(relativeTo: nil)
        let toCamera = VRMHandIKMath.normalizeSafe(
            cameraWorld - shoulder,
            fallback: SIMD3<Float>(0, 0, 1)
        )

        let context = ArmChainScoreContext(
            preferredSign: preferredSign,
            shoulder: shoulder,
            target: target,
            toCamera: toCamera,
            isLeft: isLeft
        )

        let best = candidates.max { lhs, rhs in
            scoreArmChain(lhs.solution, sign: lhs.sign, context: context)
                < scoreArmChain(rhs.solution, sign: rhs.sign, context: context)
        }
        return best?.solution
    }

    private func scoreArmChain(
        _ solution: VRMHandIKMath.ChainSolution,
        sign: Float,
        context: ArmChainScoreContext
    ) -> Float {
        let shoulder = context.shoulder
        let toCamera = context.toCamera
        let elbowVector = solution.elbow - shoulder
        let elbowDir = VRMHandIKMath.normalizeSafe(
            elbowVector,
            fallback: SIMD3<Float>(0, -1, 0)
        )
        let elbowDepth = simd_dot(elbowVector, toCamera)
        let targetDepth = simd_dot(context.target - shoulder, toCamera)
        let desiredElbowDepth = targetDepth * 0.45
        let depthScore = -abs(elbowDepth - desiredElbowDepth) * 2.0

        let outward = armOutwardDirection(shoulderWorld: shoulder, isLeft: context.isLeft)
        let outwardScore = simd_dot(elbowVector, outward) * 1.6

        let elbowForward = simd_dot(elbowDir, toCamera)
        let forwardScore = -elbowForward * 0.35

        let signBias: Float = abs(sign - context.preferredSign) < 0.001 ? 0.02 : 0.0
        return depthScore + outwardScore + forwardScore + signBias
    }

    private func armOutwardDirection(
        shoulderWorld: SIMD3<Float>,
        isLeft: Bool
    ) -> SIMD3<Float> {
        guard let cameraNode else {
            let sign: Float = isLeft ? -1 : 1
            return SIMD3<Float>(sign, 0, 0)
        }

        let cameraWorld = cameraNode.position(relativeTo: nil)
        let toCamera = VRMHandIKMath.normalizeSafe(
            cameraWorld - shoulderWorld,
            fallback: SIMD3<Float>(0, 0, 1)
        )
        let up = SIMD3<Float>(0, 1, 0)
        var right = simd_cross(toCamera, up)
        right = VRMHandIKMath.normalizeSafe(right, fallback: SIMD3<Float>(1, 0, 0))
        let sideSign: Float = isLeft ? -1 : 1
        let rawOutward = right * sideSign + SIMD3<Float>(0, -0.10, 0)
        return VRMHandIKMath.normalizeSafe(rawOutward, fallback: right * sideSign)
    }

    private func pushTargetOutwardFromTorso(
        _ target: SIMD3<Float>,
        shoulderWorld: SIMD3<Float>,
        isLeft: Bool
    ) -> SIMD3<Float> {
        let outward = armOutwardDirection(shoulderWorld: shoulderWorld, isLeft: isLeft)
        let shoulderToTarget = target - shoulderWorld
        let outwardAmount = simd_dot(shoulderToTarget, outward)
        let minimumOutward = modelHeight * 0.09
        guard outwardAmount < minimumOutward else { return target }

        return target + outward * (minimumOutward - outwardAmount)
    }

    private func enforceMinimumArmExtension(
        _ target: SIMD3<Float>,
        shoulderWorld: SIMD3<Float>,
        armSpan: Float,
        isLeft: Bool
    ) -> SIMD3<Float> {
        let minExtension = max(armSpan * 0.62, modelHeight * 0.18)
        let shoulderToTarget = target - shoulderWorld
        let currentDistance = simd_length(shoulderToTarget)
        guard currentDistance < minExtension else { return target }

        let fallback = armOutwardDirection(shoulderWorld: shoulderWorld, isLeft: isLeft)
        let direction = VRMHandIKMath.normalizeSafe(shoulderToTarget, fallback: fallback)
        return shoulderWorld + direction * minExtension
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
        node.instance?.setExpressions(expressionWeights(from: data))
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
            weights[.preset(.blinkLeft)] = blinkL
            weights[.preset(.blinkRight)] = blinkR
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
        // lookIn = towards nose; for VRM: lookLeft from avatar's perspective
        weights[.preset(.lookLeft)] = (lookInL + lookOutR) / 2.0
        weights[.preset(.lookRight)] = (lookOutL + lookInR) / 2.0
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
        guard data.isFaceDetected else { return }

        let facing: Float = node.frontDirection.z < 0 ? -1 : 1
        var pitch = facing * data.headRotation.x
        var yaw = data.headRotation.y
        var roll = facing * data.headRotation.z

        // Mirror mode: yaw and roll are reversed so avatar mirrors the viewer
        if mirrorMode {
            yaw = -yaw
            roll = -roll
        }

        // Amplify all axes by head sensitivity — Vision reports conservative values
        pitch *= headSensitivity
        yaw *= headSensitivity
        roll *= headSensitivity * 0.6 // Roll needs less amplification

        // Clamp rotation to reasonable range (±40° for head, ±15° for neck)
        let maxHeadAngle: Float = .pi / 4.5
        let maxNeckAngle: Float = .pi / 12.0

        let clampedPitch = max(-maxHeadAngle, min(maxHeadAngle, pitch))
        let clampedYaw = max(-maxHeadAngle, min(maxHeadAngle, yaw))
        let clampedRoll = max(-maxHeadAngle, min(maxHeadAngle, roll))

        for (bone, share): (HumanoidBone, Float) in [(.head, 0.7), (.neck, 0.3)] {
            let limit = bone == .head ? maxHeadAngle : maxNeckAngle
            guard let joint = node.entity(for: bone), let rest = restHeadRotations[bone] else { continue }
            let x = simd_quatf(angle: max(-limit, min(limit, clampedPitch * share)), axis: SIMD3(1, 0, 0))
            let y = simd_quatf(angle: max(-limit, min(limit, clampedYaw * share)), axis: SIMD3(0, 1, 0))
            let z = simd_quatf(angle: max(-limit, min(limit, clampedRoll * share)), axis: SIMD3(0, 0, 1))
            joint.orientation = rest * z * y * x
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
