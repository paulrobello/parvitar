// SPDX-License-Identifier: MIT

@testable import Parvitar
import XCTest

@MainActor
final class TrackingPipelineTests: XCTestCase {
    private func makeState() throws -> AppState {
        try AppState(defaults: XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
    }

    func testStabilizationRecoversInNewLocationAndNeverFreezesHands() throws {
        let state = try makeState()
        let pipeline = PipelineManager()
        var frame = BlendshapeData.empty
        frame.isFaceDetected = true
        frame.faceBounds = SIMD4(0.1, 0.2, 0.3, 0.4)
        frame.leftHand.isDetected = true
        frame.gestures = [.peace]
        pipeline.acceptTracking(frame, appState: state)
        frame.isFaceDetected = false
        frame.leftHand = HandData()
        frame.gestures = []
        pipeline.acceptTracking(frame, appState: state)
        XCTAssertFalse(state.isFaceDetected)
        XCTAssertFalse(state.latestBlendshapes.leftHand.isDetected)
        XCTAssertTrue(state.latestBlendshapes.gestures.isEmpty)
        frame.isFaceDetected = true
        frame.faceBounds.x = 0.6
        frame.rightHand.isDetected = true
        frame.gestures = [.point]
        for index in 1 ... 4 {
            frame.timestamp = Double(index)
            pipeline.acceptTracking(frame, appState: state)
            XCTAssertEqual(state.latestBlendshapes.faceBounds.x, index == 4 ? 0.6 : 0.1)
            XCTAssertEqual(state.latestBlendshapes.timestamp, frame.timestamp)
            XCTAssertTrue(state.latestBlendshapes.rightHand.isDetected)
            XCTAssertEqual(state.latestBlendshapes.gestures, [.point])
        }
        state.isHandTrackingEnabled = false
        pipeline.acceptTracking(frame, appState: state)
        XCTAssertFalse(state.latestBlendshapes.rightHand.isDetected)
        XCTAssertTrue(state.latestBlendshapes.gestures.isEmpty)
    }

    func testAlternatingOutliersDoNotReleaseHold() throws {
        let state = try makeState()
        let pipeline = PipelineManager()
        var frame = BlendshapeData.empty
        frame.isFaceDetected = true
        pipeline.acceptTracking(frame, appState: state)
        for index in 0 ..< 12 {
            frame.headRotation.z = index.isMultiple(of: 2) ? 1.2 : -1.2
            pipeline.acceptTracking(frame, appState: state)
            XCTAssertEqual(state.latestBlendshapes.headRotation.z, 0)
        }
        state.useTrackingStabilization = false
        pipeline.acceptTracking(frame, appState: state)
        XCTAssertEqual(state.latestBlendshapes.headRotation.z, -1.2)
    }

    func testFallbackDoesNotOverwriteLiveVisionTuning() throws {
        let state = try makeState()
        let pipeline = PipelineManager()
        let tracker = VisionTracker()
        pipeline.tracker = tracker
        pipeline.setMouthSmoothing(0.75)
        pipeline.setHandSmoothing(0.25)
        pipeline.setHandTrackingEnabled(false)
        pipeline.audioManager.currentVolume = 0.9
        var frame = BlendshapeData.empty
        frame[.jawOpen] = 0.4
        frame.isFaceDetected = true
        pipeline.applyAudioMouth(to: &frame, appState: state)
        XCTAssertEqual(frame[.jawOpen], 0.4)
        frame.isFaceDetected = false
        pipeline.applyAudioMouth(to: &frame, appState: state)
        XCTAssertEqual(frame[.jawOpen], 0.9)
        XCTAssertEqual(tracker.tuning.mouthSmoothing, 0.75)
        XCTAssertEqual(tracker.tuning.handSmoothing, 0.25)
        XCTAssertFalse(tracker.isHandTrackingEnabled)
    }

    func testRendererChangeReplacesActiveRendererAndKeepsTrackingSession() throws {
        let state = try makeState()
        let pipeline = PipelineManager()
        let session = UUID()
        pipeline.sessionID = session
        pipeline.activeState = state
        pipeline.isRunning = true
        pipeline.tracker = VisionTracker()
        state.rendererType = .mock
        pipeline.configureRenderer(appState: state)
        XCTAssertTrue(pipeline.renderer is MockRenderer)
        state.rendererType = .procedural
        pipeline.renderFrame(appState: state)
        XCTAssertTrue(pipeline.renderer is ProceduralAvatarRenderer)
        XCTAssertEqual(pipeline.sessionID, session)
        XCTAssertNotNil(pipeline.previewImage)
    }
}
