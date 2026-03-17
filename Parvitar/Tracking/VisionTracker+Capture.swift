// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation
import Vision

enum VisionTrackerCapture {
    struct RequestBundle {
        var landmarkRequest: VNDetectFaceLandmarksRequest
        var handRequest: VNDetectHumanHandPoseRequest?
        var requests: [VNRequest]
    }

    struct FilterResetContext {
        var blendshapeFilters: [Blendshape: OneEuroFilter1D]
        var headRotationFilter: OneEuroFilter3D
        var headTranslationFilter: OneEuroFilter3D
        var faceBoundsCenterFilter: OneEuroFilter2D
        var faceBoundsSizeFilter: OneEuroFilter2D
        var leftHandFilters: [HandJoint: OneEuroFilter2D]
        var rightHandFilters: [HandJoint: OneEuroFilter2D]
    }

    static func makeRequestBundle(isHandTrackingEnabled: Bool) -> RequestBundle {
        let landmarkRequest = VNDetectFaceLandmarksRequest()
        landmarkRequest.revision = VNDetectFaceLandmarksRequestRevision3

        var requests: [VNRequest] = [landmarkRequest]
        var handRequest: VNDetectHumanHandPoseRequest?

        if isHandTrackingEnabled {
            let hr = VNDetectHumanHandPoseRequest()
            hr.maximumHandCount = 2
            handRequest = hr
            requests.append(hr)
        }

        return RequestBundle(
            landmarkRequest: landmarkRequest,
            handRequest: handRequest,
            requests: requests
        )
    }

    static func makeNoFaceData(
        timestamp: TimeInterval,
        previousData: BlendshapeData?
    ) -> BlendshapeData {
        var data = BlendshapeData.empty
        data.timestamp = timestamp
        data.isFaceDetected = false
        if let prev = previousData {
            data.headRotation = prev.headRotation
            data.headTranslation = prev.headTranslation
            data.faceBounds = prev.faceBounds
        }
        return data
    }

    static func resetFilters(using context: FilterResetContext) {
        for filter in context.blendshapeFilters.values {
            filter.reset()
        }
        context.headRotationFilter.reset()
        context.headTranslationFilter.reset()
        context.faceBoundsCenterFilter.reset()
        context.faceBoundsSizeFilter.reset()
        for filter in context.leftHandFilters.values {
            filter.reset()
        }
        for filter in context.rightHandFilters.values {
            filter.reset()
        }
    }
}
