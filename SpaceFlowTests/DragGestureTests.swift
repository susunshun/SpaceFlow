import XCTest

final class DragGestureTests: XCTestCase {
    func testArmedClickHasNoNativeEvents() {
        var drag = DragGesture(pointsPerUnit: 200, now: 0)
        drag.add(delta: 3, at: 0.01)
        XCTAssertNil(drag.frame(at: 0.02))
        XCTAssertNil(drag.finish(at: 0.03, cancel: false))
    }

    func testCoalescesInputAndHoldsPositionUntilMoved() throws {
        var drag = DragGesture(pointsPerUnit: 200, now: 0)
        for _ in 0..<20 {
            drag.add(delta: 2, at: 0.004)
        }
        let begin = try XCTUnwrap(drag.frame(at: 0.008))
        XCTAssertEqual(begin.phase, .began)
        XCTAssertEqual(begin.progress, 0.18, accuracy: 0.0001)
        XCTAssertNil(drag.frame(at: 1.0))
        drag.add(delta: -60, at: 1.01)
        let reversed = try XCTUnwrap(drag.frame(at: 1.016))
        XCTAssertEqual(reversed.phase, .changed)
        XCTAssertEqual(reversed.progress, -0.08, accuracy: 0.0001)
        XCTAssertEqual(drag.finish(at: 1.2, cancel: false)?.phase, .cancelled)
    }

    func testLongDragCommitsAndForcedCancellationWins() throws {
        var drag = DragGesture(pointsPerUnit: 200, now: 0)
        drag.add(delta: -115, at: 0.01)
        _ = drag.frame(at: 0.02)
        XCTAssertEqual(drag.finish(at: 1, cancel: false)?.phase, .ended)
        XCTAssertEqual(drag.finish(at: 1, cancel: false)?.velocity, 0)
        XCTAssertEqual(drag.finish(at: 1, cancel: true)?.phase, .cancelled)
    }

    func testShortFlickCommitsOnlyWhileVelocityIsRecent() throws {
        var drag = DragGesture(pointsPerUnit: 200, now: 0)
        drag.add(delta: -10, at: 0.01)
        _ = drag.frame(at: 0.02)
        drag.add(delta: -30, at: 0.027)
        _ = drag.frame(at: 0.03)
        let release = try XCTUnwrap(drag.finish(at: 0.04, cancel: false))
        XCTAssertEqual(release.phase, .ended)
        XCTAssertLessThan(release.velocity, 0)
        XCTAssertEqual(drag.finish(at: 0.15, cancel: false)?.phase, .cancelled)
    }

    func testProgressIsLimitedToOneUnitAndImmediatelyReverses() throws {
        var drag = DragGesture(pointsPerUnit: 200, now: 0)
        drag.add(delta: 1_000, at: 0.01)
        XCTAssertEqual(drag.frame(at: 0.02)?.progress, 1)
        drag.add(delta: -10, at: 0.027)
        let reversal = try XCTUnwrap(drag.frame(at: 0.03))
        XCTAssertEqual(reversal.progress, 0.95, accuracy: 0.0001)
        XCTAssertEqual(drag.finish(at: 0.04, cancel: false)?.velocity, 0)
    }

    func testKilohertzInputProducesAtMostOneUpdatePerClockTick() {
        for rate in [60, 120] {
            var drag = DragGesture(pointsPerUnit: 2000, now: 0)
            var inputIndex = 0
            var frames: [DragGesture.Frame] = []
            for frameIndex in 1...rate {
                let lastInput = frameIndex * 1000 / rate
                while inputIndex < lastInput {
                    inputIndex += 1
                    drag.add(delta: 1, at: Double(inputIndex) / 1000)
                }
                if let frame = drag.frame(at: Double(frameIndex) / Double(rate)) {
                    frames.append(frame)
                }
            }

            XCTAssertEqual(frames.count, rate)
            XCTAssertEqual(frames.first?.phase, .began)
            XCTAssertEqual(frames.last?.progress, 0.498)
        }
    }

    func testMotionPastProgressLimitDoesNotReviveOldReleaseVelocity() {
        var drag = DragGesture(pointsPerUnit: 200, now: 0)
        drag.add(delta: 20, at: 0.01)
        _ = drag.frame(at: 0.02)
        drag.add(delta: 250, at: 0.028)
        _ = drag.frame(at: 0.03)
        drag.add(delta: 6, at: 1.01)
        XCTAssertNil(drag.frame(at: 1.02))
        XCTAssertEqual(drag.finish(at: 1.03, cancel: false)?.phase, .ended)
        XCTAssertEqual(drag.finish(at: 1.03, cancel: false)?.velocity, 0)
    }

    func testCustomDeadZoneAndCommitDistanceApplyToDrag() {
        let tuning = MotionTuning(dragDeadZone: 12, commitDistance: 0.7)
        var drag = DragGesture(pointsPerUnit: 200, now: 0, tuning: tuning)
        drag.add(delta: 10, at: 0.01)
        XCTAssertNil(drag.frame(at: 0.02))
        drag.add(delta: 105, at: 0.03)
        XCTAssertEqual(drag.frame(at: 0.04)?.progress, 0.515)
        XCTAssertEqual(drag.finish(at: 0.15, cancel: false)?.phase, .cancelled)
        drag.add(delta: 50, at: 0.18)
        _ = drag.frame(at: 0.20)
        XCTAssertEqual(drag.finish(at: 0.30, cancel: false)?.phase, .ended)
    }

    func testPreferencesSaveAndReloadWithoutWritingApplicationDefaults() throws {
        let name = "SpaceFlowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(SettingsStore.loadPreferences(from: defaults), AppPreferences())

        let preferences = AppPreferences(enabled: true, showMenuBarIcon: false, cadence: .display,
                                        motion: MotionTuning(dragSensitivity: 1.5, wheelSensitivity: 1.2),
                                        debugLogging: true)
        SettingsStore.savePreferences(preferences, to: defaults)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
        XCTAssertEqual(SettingsStore.loadPreferences(from: reopened), preferences)
    }
}
