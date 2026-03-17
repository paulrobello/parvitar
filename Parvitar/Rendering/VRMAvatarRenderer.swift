// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import AppKit
import CoreVideo
import Foundation
import os
import SceneKit
import simd
import VRMKit
import VRMSceneKit

/// Errors that can occur when loading a VRM model.
enum VRMLoadError: LocalizedError {
    case fileUnreadable(String, String)
    case unsupportedVersion(String)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case let .fileUnreadable(name, reason): "Cannot read \(name): \(reason)"
        case let .unsupportedVersion(msg): msg
        case let .parseFailed(msg): "Failed to parse VRM: \(msg)"
        }
    }
}

/// Renders a VRM avatar driven by face tracking blendshape data.
///
/// Uses VRMSceneKit (SceneKit-based) for macOS 14+ compatibility.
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
        var upperBone: Humanoid.Bones
        var lowerBone: Humanoid.Bones
        var handBone: Humanoid.Bones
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

    private var offscreenRenderer: OffscreenRendererInternal?
    private var vrmScene: VRMScene?
    private var vrmNode: VRMNode?
    private var latestData = BlendshapeData.empty
    private let startTime = CACurrentMediaTime()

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
    private var cameraNode: SCNNode?
    /// Base model height used for camera positioning.
    private var modelHeight: Float = 1.5
    /// Base look-at Y coordinate.
    private var baseLookAtY: Float = 1.0
    /// Rest model position for additive head-translation offsets.
    private var baseModelPosition = SCNVector3(0, 0, 0)

    // MARK: - Emotes

    /// Active emotes with their remaining intensity (fades from 1.0 → 0.0).
    private var activeEmotes: [BlendShapePreset: Float] = [:]
    /// Duration in seconds for an emote to fully fade out.
    private let emoteFadeDuration: Float = 1.5
    /// Duration in seconds the emote stays at peak before fading.
    private let emoteHoldDuration: Float = 0.5
    /// Tracks time since each emote was triggered.
    private var emoteTriggerTimes: [BlendShapePreset: TimeInterval] = [:]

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
    func triggerEmote(_ preset: BlendShapePreset) {
        activeEmotes[preset] = 1.0
        emoteTriggerTimes[preset] = CACurrentMediaTime()
    }

    // MARK: - AvatarRenderer Protocol

    func loadModel(from url: URL) async throws {
        logger.info("Loading VRM model: \(url.lastPathComponent)")

        // Read file data while security-scoped access may be active.
        // This avoids issues where VRMSceneLoader's internal Data(contentsOf:)
        // fails because the security scope has expired.
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            logger.error("Cannot read VRM file: \(error.localizedDescription)")
            throw VRMLoadError.fileUnreadable(url.lastPathComponent, error.localizedDescription)
        }

        // Try loading as VRM 0.x (the only version VRMSceneKit fully supports)
        let loader: VRMSceneLoader
        do {
            loader = try VRMSceneLoader(withData: data)
        } catch {
            // Check if this is a VRM 1.0 file
            if (try? VRM1(data: data)) != nil {
                logger.error("VRM 1.0 file detected — not supported by current renderer")
                throw VRMLoadError.unsupportedVersion("VRM 1.0 files are not yet supported. Please use a VRM 0.x model.")
            }
            logger.error("Failed to parse VRM: \(error.localizedDescription)")
            throw VRMLoadError.parseFailed(error.localizedDescription)
        }

        let scene = try loader.loadScene()

        vrmScene = scene
        vrmNode = scene.vrmNode
        baseModelPosition = scene.vrmNode.position

        // Rotate model 180° so it faces the camera at +Z
        scene.vrmNode.eulerAngles.y = .pi

        setupScene(scene)
        poseArmsDown(scene.vrmNode)
        captureArmRigPoses(scene.vrmNode)
        setupOffscreenRenderer(scene: scene)

        isReady = true
        logger.info("VRM model loaded — node: \(scene.vrmNode.name ?? "unnamed")")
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

        // Update spring bone physics
        let elapsed = CACurrentMediaTime() - startTime
        vrmNode.update(at: elapsed)

        return offscreenRenderer.render(atTime: elapsed)
    }

    func cleanup() {
        offscreenRenderer?.cleanup()
        offscreenRenderer = nil
        vrmScene = nil
        vrmNode = nil
        leftArmRigPose = nil
        rightArmRigPose = nil
        isReady = false
        logger.info("VRM renderer cleaned up")
    }

    // MARK: - Arm Pose

    /// Rotates the arms down from T-pose to a natural resting position.
    private func poseArmsDown(_ node: VRMNode) {
        // Upper arms: rotate around Z to bring down from T-pose.
        // Model faces +Z (rotated 180° around Y), so left arm Z+ = down, right arm Z- = down.
        let armAngle: Float = 65 * .pi / 180 // degrees down from T-pose

        if let leftUpperArm = node.humanoid.node(for: .leftUpperArm) {
            leftUpperArm.eulerAngles = SCNVector3(0, 0, armAngle)
        }
        if let rightUpperArm = node.humanoid.node(for: .rightUpperArm) {
            rightUpperArm.eulerAngles = SCNVector3(0, 0, -armAngle)
        }

        // Slight elbow bend for natural resting look
        let elbowBend: Float = 15 * .pi / 180

        if let leftLowerArm = node.humanoid.node(for: .leftLowerArm) {
            leftLowerArm.eulerAngles = SCNVector3(0, elbowBend, 0)
        }
        if let rightLowerArm = node.humanoid.node(for: .rightLowerArm) {
            rightLowerArm.eulerAngles = SCNVector3(0, -elbowBend, 0)
        }

        logger.debug("Arms posed down from T-pose")
    }

    /// Captures arm rest-pose data used by the runtime IK solver.
    private func captureArmRigPoses(_ node: VRMNode) {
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
        _ node: VRMNode,
        upperBone: Humanoid.Bones,
        lowerBone: Humanoid.Bones,
        handBone: Humanoid.Bones
    ) -> ArmIKRigPose? {
        guard let upper = node.humanoid.node(for: upperBone),
              let lower = node.humanoid.node(for: lowerBone),
              let hand = node.humanoid.node(for: handBone),
              let upperParent = upper.parent,
              let lowerParent = lower.parent
        else {
            return nil
        }

        let upperWorld = upper.simdWorldPosition
        let lowerWorld = lower.simdWorldPosition
        let handWorld = hand.simdWorldPosition

        let upperInParent = upperParent.simdConvertPosition(upperWorld, from: nil)
        let lowerInUpperParent = upperParent.simdConvertPosition(lowerWorld, from: nil)
        let lowerInParent = lowerParent.simdConvertPosition(lowerWorld, from: nil)
        let handInLowerParent = lowerParent.simdConvertPosition(handWorld, from: nil)

        let upperDirection = VRMHandIKMath.normalizeSafe(
            lowerInUpperParent - upperInParent,
            fallback: SIMD3<Float>(0, -1, 0)
        )
        let lowerDirection = VRMHandIKMath.normalizeSafe(
            handInLowerParent - lowerInParent,
            fallback: SIMD3<Float>(0, -1, 0)
        )

        return ArmIKRigPose(
            upperRestOrientation: upper.simdOrientation,
            lowerRestOrientation: lower.simdOrientation,
            handRestOrientation: hand.simdOrientation,
            upperRestDirectionInParent: upperDirection,
            lowerRestDirectionInParent: lowerDirection,
            upperLength: max(0.001, simd_length(lowerWorld - upperWorld)),
            lowerLength: max(0.001, simd_length(handWorld - lowerWorld))
        )
    }

    private func applyHandArmIK(to node: VRMNode, from data: BlendshapeData) {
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
        on node: VRMNode,
        config: ArmIKConfig
    ) {
        guard let rigPose = config.rigPose,
              let upper = node.humanoid.node(for: config.upperBone),
              let lower = node.humanoid.node(for: config.lowerBone),
              let handNode = node.humanoid.node(for: config.handBone),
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

        let shoulderWorld = upper.simdWorldPosition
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

        let upperPositionInParent = upperParent.simdConvertPosition(shoulderWorld, from: nil)
        let elbowInUpperParent = upperParent.simdConvertPosition(chain.elbow, from: nil)
        let upperDesiredDirection = VRMHandIKMath.normalizeSafe(
            elbowInUpperParent - upperPositionInParent,
            fallback: rigPose.upperRestDirectionInParent
        )
        let upperTargetOrientation = orientation(
            fromRest: rigPose.upperRestOrientation,
            restDirectionInParent: rigPose.upperRestDirectionInParent,
            desiredDirectionInParent: upperDesiredDirection
        )

        let blendedUpper = simd_slerp(upper.simdOrientation, upperTargetOrientation, ikBlendFactor)
        upper.simdOrientation = blendedUpper

        // Recompute lower-arm direction after upper-arm has moved so the solve stays in the
        // correct parent frame and does not drift behind the torso.
        let lowerWorld = lower.simdWorldPosition
        let lowerPositionInParent = lowerParent.simdConvertPosition(lowerWorld, from: nil)
        let wristInLowerParent = lowerParent.simdConvertPosition(chain.wrist, from: nil)
        let lowerDesiredDirection = VRMHandIKMath.normalizeSafe(
            wristInLowerParent - lowerPositionInParent,
            fallback: rigPose.lowerRestDirectionInParent
        )
        let lowerTargetOrientation = orientation(
            fromRest: rigPose.lowerRestOrientation,
            restDirectionInParent: rigPose.lowerRestDirectionInParent,
            desiredDirectionInParent: lowerDesiredDirection
        )
        lower.simdOrientation = simd_slerp(lower.simdOrientation, lowerTargetOrientation, ikBlendFactor)
        handNode.simdOrientation = simd_slerp(
            handNode.simdOrientation,
            handOrientationTarget(for: hand, isLeft: config.isLeft, rest: rigPose.handRestOrientation),
            ikBlendFactor * 0.8
        )
    }

    private func relaxArm(
        upper: SCNNode,
        lower: SCNNode,
        hand: SCNNode,
        rigPose: ArmIKRigPose
    ) {
        upper.simdOrientation = simd_slerp(upper.simdOrientation, rigPose.upperRestOrientation, ikRelaxBlendFactor)
        lower.simdOrientation = simd_slerp(lower.simdOrientation, rigPose.lowerRestOrientation, ikRelaxBlendFactor)
        hand.simdOrientation = simd_slerp(hand.simdOrientation, rigPose.handRestOrientation, ikRelaxBlendFactor)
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
        let delta: simd_quatf = if dotValue < -0.999 {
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

        let cameraWorld = cameraNode.simdWorldPosition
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

        let cameraWorld = cameraNode.simdWorldPosition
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

        let cameraWorld = cameraNode.simdWorldPosition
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

    private func setupScene(_ scene: VRMScene) {
        // Compute model bounds to auto-position the camera
        let (bbMin, bbMax) = scene.vrmNode.boundingBox
        let height = Float(bbMax.y)
        logger.info("Model bounding box: min=(\(bbMin.x), \(bbMin.y), \(bbMin.z)) max=(\(bbMax.x), \(bbMax.y), \(bbMax.z))")

        // Fallback for models with degenerate bounds
        modelHeight = height > 0.01 ? height : 1.5
        baseLookAtY = modelHeight * 0.75

        let mh = modelHeight
        let ly = baseLookAtY
        logger.info("Camera setup: modelHeight=\(mh), baseLookAtY=\(ly)")

        // Camera
        let camNode = SCNNode()
        camNode.camera = SCNCamera()
        camNode.camera?.zNear = 0.01
        camNode.camera?.zFar = 100
        camNode.camera?.fieldOfView = 30
        scene.rootNode.addChildNode(camNode)
        cameraNode = camNode
        updateCamera()

        // Ambient light for base illumination
        let ambientLight = SCNNode()
        ambientLight.light = SCNLight()
        ambientLight.light?.type = .ambient
        ambientLight.light?.color = NSColor(white: 0.4, alpha: 1.0)
        scene.rootNode.addChildNode(ambientLight)

        // Key light from upper-right front
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.color = NSColor(white: 0.8, alpha: 1.0)
        keyLight.light?.castsShadow = false
        keyLight.position = SCNVector3(modelHeight * 0.7, modelHeight * 1.4, modelHeight * 0.7)
        keyLight.look(at: SCNVector3(0, baseLookAtY, 0))
        scene.rootNode.addChildNode(keyLight)

        // Fill light from left
        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.color = NSColor(white: 0.3, alpha: 1.0)
        fillLight.position = SCNVector3(-modelHeight * 0.7, modelHeight * 1.0, modelHeight * 0.35)
        fillLight.look(at: SCNVector3(0, baseLookAtY, 0))
        scene.rootNode.addChildNode(fillLight)

        // Apply background
        applyBackground(to: scene)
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

        cameraNode.position = SCNVector3(camX, camY, camZ)
        cameraNode.look(at: SCNVector3(0, lookAtY - modelHeight * 0.02, 0))
    }

    /// Resets camera to default position.
    func resetCamera() {
        cameraZoom = 1.0
        cameraOrbit = 0.0
        cameraHeightOffset = 0.0
        updateCamera()
    }

    /// Updates the scene background based on the current background settings.
    func updateBackground() {
        guard let scene = vrmScene else { return }
        applyBackground(to: scene)
    }

    private func applyBackground(to scene: SCNScene) {
        switch backgroundMode {
        case .solidColor:
            scene.background.contents = backgroundColor

        case .customImage:
            if let url = backgroundImageURL {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let image = NSImage(contentsOf: url) {
                    scene.background.contents = image
                } else {
                    logger.warning("Failed to load background image: \(url.lastPathComponent)")
                    scene.background.contents = backgroundColor
                }
            } else {
                scene.background.contents = backgroundColor
            }

        case .greenScreen:
            scene.background.contents = NSColor(red: 0, green: 1, blue: 0, alpha: 1)

        case .transparent:
            scene.background.contents = NSColor.clear
        }
    }

    private func setupOffscreenRenderer(scene: SCNScene) {
        do {
            let renderer = try OffscreenRendererInternal(
                width: ParvitarConstants.defaultWidth,
                height: ParvitarConstants.defaultHeight
            )
            renderer.scene = scene
            // Find camera node we added
            if let cameraNode = scene.rootNode.childNodes.first(where: { $0.camera != nil }) {
                renderer.pointOfView = cameraNode
            }
            offscreenRenderer = renderer
        } catch {
            logger.error("Failed to create offscreen renderer: \(error.localizedDescription)")
        }
    }

    // MARK: - Blendshape Mapping (ARKit → VRM)

    /// Maps our 52 ARKit-compatible blendshapes to VRM's ~16 blend shape presets.
    ///
    /// VRM presets are coarser than ARKit — we combine multiple ARKit shapes
    /// into each VRM preset for natural-looking expressions.
    private func applyBlendshapes(to node: VRMNode, from data: BlendshapeData) {
        guard data.isFaceDetected else {
            // Reset to neutral when no face detected
            resetBlendshapes(node)
            return
        }

        // --- Blink ---
        let blinkL = data[.eyeBlinkLeft]
        let blinkR = data[.eyeBlinkRight]

        node.setBlendShape(value: CGFloat(blinkL), for: .preset(.blinkL))
        node.setBlendShape(value: CGFloat(blinkR), for: .preset(.blinkR))
        node.setBlendShape(value: CGFloat(min(blinkL, blinkR)), for: .preset(.blink))

        // --- Joy (smile) ---
        let smileL = data[.mouthSmileLeft]
        let smileR = data[.mouthSmileRight]
        let joy = (smileL + smileR) / 2.0
        node.setBlendShape(value: CGFloat(joy), for: .preset(.joy))

        // --- Angry (brow down + squint) ---
        let browDownL = data[.browDownLeft]
        let browDownR = data[.browDownRight]
        let squintL = data[.eyeSquintLeft]
        let squintR = data[.eyeSquintRight]
        let angry = ((browDownL + browDownR) / 2.0 * 0.7) + ((squintL + squintR) / 2.0 * 0.3)
        node.setBlendShape(value: CGFloat(angry), for: .preset(.angry))

        // --- Sorrow (frown + brow inner up) ---
        let frownL = data[.mouthFrownLeft]
        let frownR = data[.mouthFrownRight]
        let browInnerUp = data[.browInnerUp]
        let sorrow = ((frownL + frownR) / 2.0 * 0.6) + (browInnerUp * 0.4)
        node.setBlendShape(value: CGFloat(sorrow), for: .preset(.sorrow))

        // --- Fun (brow up + wide eyes) ---
        let browOuterUpL = data[.browOuterUpLeft]
        let browOuterUpR = data[.browOuterUpRight]
        let eyeWideL = data[.eyeWideLeft]
        let eyeWideR = data[.eyeWideRight]
        let fun = ((browOuterUpL + browOuterUpR) / 2.0 * 0.5) + ((eyeWideL + eyeWideR) / 2.0 * 0.5)
        node.setBlendShape(value: CGFloat(fun), for: .preset(.fun))

        // --- Visemes (mouth shapes for speech) ---
        let jawOpen = data[.jawOpen]
        let mouthPucker = data[.mouthPucker]
        let mouthFunnel = data[.mouthFunnel]

        // "A" — wide open mouth
        node.setBlendShape(value: CGFloat(jawOpen * (1.0 - mouthPucker)), for: .preset(.a))

        // "I" — slight open with smile
        let visemeI = min(1.0, jawOpen * 0.3 + joy * 0.5)
        node.setBlendShape(value: CGFloat(visemeI), for: .preset(.i))

        // "U" — pursed lips
        node.setBlendShape(value: CGFloat(mouthPucker), for: .preset(.u))

        // "E" — slight open, lips spread
        let visemeE = min(1.0, jawOpen * 0.4 + joy * 0.3)
        node.setBlendShape(value: CGFloat(visemeE), for: .preset(.e))

        // "O" — round open mouth
        node.setBlendShape(value: CGFloat(mouthFunnel), for: .preset(.o))

        // --- Emotes (override tracked values when active) ---
        updateEmotes()
        for (preset, intensity) in activeEmotes where intensity > 0 {
            node.setBlendShape(value: CGFloat(intensity), for: .preset(preset))
        }

        // --- Eye Gaze ---
        let lookUpL = data[.eyeLookUpLeft]
        let lookUpR = data[.eyeLookUpRight]
        let lookDownL = data[.eyeLookDownLeft]
        let lookDownR = data[.eyeLookDownRight]
        let lookInL = data[.eyeLookInLeft]
        let lookOutL = data[.eyeLookOutLeft]
        let lookInR = data[.eyeLookInRight]
        let lookOutR = data[.eyeLookOutRight]

        node.setBlendShape(value: CGFloat((lookUpL + lookUpR) / 2.0), for: .preset(.lookUp))
        node.setBlendShape(value: CGFloat((lookDownL + lookDownR) / 2.0), for: .preset(.lookDown))
        // lookIn = towards nose; for VRM: lookLeft from avatar's perspective
        node.setBlendShape(value: CGFloat((lookInL + lookOutR) / 2.0), for: .preset(.lookLeft))
        node.setBlendShape(value: CGFloat((lookOutL + lookInR) / 2.0), for: .preset(.lookRight))

        applyGestureOverrides(to: node, gestures: data.gestures)
    }

    private func applyGestureOverrides(to node: VRMNode, gestures: Set<HandGesture>) {
        if gestures.contains(.thumbsUp) {
            node.setBlendShape(value: 0.95, for: .preset(.joy))
        }
        if gestures.contains(.peace) {
            node.setBlendShape(value: 0.85, for: .preset(.fun))
        }
        if gestures.contains(.point) {
            node.setBlendShape(value: 0.65, for: .preset(.angry))
        }
        if gestures.contains(.openPalm) {
            node.setBlendShape(value: 0.35, for: .preset(.fun))
        }
    }

    private func resetBlendshapes(_ node: VRMNode) {
        let presets: [BlendShapePreset] = [
            .blink, .blinkL, .blinkR,
            .joy, .angry, .sorrow, .fun,
            .a, .i, .u, .e, .o,
            .lookUp, .lookDown, .lookLeft, .lookRight,
            .neutral
        ]
        for preset in presets {
            node.setBlendShape(value: 0.0, for: .preset(preset))
        }
        node.setBlendShape(value: 1.0, for: .preset(.neutral))
    }

    // MARK: - Head Rotation

    /// Applies head pose from tracking data to the VRM humanoid skeleton.
    ///
    /// Splits rotation between neck (30%) and head (70%) for natural movement.
    /// Model is rotated 180° around Y, so pitch is negated and roll is negated
    /// to compensate. Mirror mode additionally negates yaw only.
    private func applyHeadRotation(to node: VRMNode, from data: BlendshapeData) {
        guard data.isFaceDetected else { return }

        // Compensate for 180° model rotation around Y:
        // X axis (pitch) and Z axis (roll) are flipped by the 180° Y rotation
        var pitch = -data.headRotation.x
        var yaw = data.headRotation.y
        var roll = -data.headRotation.z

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

        // Head gets 70% of rotation
        if let headBone = node.humanoid.node(for: .head) {
            headBone.eulerAngles = SCNVector3(
                clampedPitch * 0.7,
                clampedYaw * 0.7,
                clampedRoll * 0.7
            )
        }

        // Neck gets 30% of rotation
        if let neckBone = node.humanoid.node(for: .neck) {
            neckBone.eulerAngles = SCNVector3(
                max(-maxNeckAngle, min(maxNeckAngle, clampedPitch * 0.3)),
                max(-maxNeckAngle, min(maxNeckAngle, clampedYaw * 0.3)),
                max(-maxNeckAngle, min(maxNeckAngle, clampedRoll * 0.3))
            )
        }
    }

    /// Applies coarse head translation as subtle model-root parallax.
    private func applyHeadTranslation(to node: VRMNode, from data: BlendshapeData) {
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

        let xOffset = CGFloat(tx * modelHeight * 0.28)
        let yOffset = CGFloat(ty * modelHeight * 0.22)
        let zOffset = CGFloat(-tz * modelHeight * 0.18)
        node.position = SCNVector3(
            baseModelPosition.x + xOffset,
            baseModelPosition.y + yOffset,
            baseModelPosition.z + zOffset
        )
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

// MARK: - Internal Offscreen Renderer Wrapper

@MainActor
private final class OffscreenRendererInternal {
    let width: Int32
    let height: Int32
    private let renderer: OffscreenRenderer

    var scene: SCNScene? {
        get { renderer.scene }
        set { renderer.scene = newValue }
    }

    var pointOfView: SCNNode? {
        get { renderer.pointOfView }
        set { renderer.pointOfView = newValue }
    }

    init(width: Int32, height: Int32) throws {
        self.width = width
        self.height = height
        renderer = try OffscreenRenderer(width: width, height: height)
    }

    func render(atTime time: TimeInterval) -> CVPixelBuffer? {
        renderer.render(atTime: time)
    }

    func cleanup() {
        renderer.cleanup()
    }
}
