import CoreGraphics
import XCTest

final class GestureControllerTests: XCTestCase {
    private var frames: [DragGesture.Frame] = []

    private func controller(postStatus: @escaping (DragGesture.Frame) -> Bool = { _ in true }) -> GestureController {
        GestureController(retryLegacyTerminal: false) { frame, _ in
            self.frames.append(frame)
            return postStatus(frame)
        }
    }

    private func arm(_ controller: GestureController) {
        controller.arm(button: .left, modifiers: .maskAlternate, origin: .zero, pointsPerUnit: 200, at: 0)
    }

    private func startMovement(_ controller: GestureController) {
        arm(controller)
        controller.drag(by: 20, modifiers: .maskAlternate, at: 0.01)
        controller.flush(at: 0.02)
    }

    func testReleaseWithoutPublishedBeginDoesNotSendNativeEvents() {
        let controller = controller()
        arm(controller)
        controller.drag(by: 100, modifiers: .maskAlternate, at: 0.01)
        controller.release(at: 0.012)
        XCTAssertTrue(frames.isEmpty)
        XCTAssertNil(controller.capturedButton)
    }

    func testNormalReleaseDeliversPendingProgressBeforeEnding() {
        let controller = controller()
        startMovement(controller)
        controller.drag(by: 90, modifiers: .maskAlternate, at: 0.03)
        controller.release(at: 0.04)

        XCTAssertEqual(frames.map(\.phase), [.began, .changed, .ended])
        XCTAssertEqual(frames.last?.progress, frames.dropLast().last?.progress)
        XCTAssertNil(controller.capturedButton)
    }

    func testModifierReleaseCancelsAtLastDeliveredProgress() {
        let controller = controller()
        startMovement(controller)
        controller.drag(by: 100, modifiers: .maskAlternate, at: 0.03)
        controller.updateModifiers([])
        XCTAssertEqual(controller.capturedButton, .left)
        controller.release(at: 0.05)

        XCTAssertEqual(frames.map(\.phase), [.began, .cancelled])
        XCTAssertEqual(frames.first?.progress, frames.last?.progress)
        XCTAssertEqual(frames.last?.velocity, 0)
        XCTAssertNil(controller.capturedButton)
    }

    func testWatchdogCancelsLostButtonAndClearsOwnership() {
        let controller = controller()
        startMovement(controller)
        controller.checkRecovery(at: 0.25, isButtonPressed: { _ in false })

        XCTAssertEqual(frames.map(\.phase), [.began, .cancelled])
        XCTAssertFalse(controller.hasSession)
        XCTAssertNil(controller.capturedButton)
    }

    func testWatchdogCancelsOverlongDragWithoutReleasingCapturedButton() {
        let controller = controller()
        startMovement(controller)
        controller.checkRecovery(at: 20, isButtonPressed: { _ in true })

        XCTAssertEqual(frames.map(\.phase), [.began, .cancelled])
        XCTAssertFalse(controller.hasSession)
        XCTAssertEqual(controller.capturedButton, .left)
        controller.release(at: 21)
        XCTAssertEqual(frames.map(\.phase), [.began, .cancelled])
    }

    func testFailedChangedEventCancelsAtLastDeliveredProgress() {
        let controller = controller { $0.phase != .changed }
        startMovement(controller)
        var failures = 0
        controller.onFailure = { _ in failures += 1 }

        controller.drag(by: 120, modifiers: .maskAlternate, at: 0.03)
        controller.flush(at: 0.04)
        controller.release(at: 0.05)

        XCTAssertEqual(frames.map(\.phase), [.began, .changed, .cancelled])
        XCTAssertEqual(frames.last?.progress, frames.first?.progress)
        XCTAssertEqual(failures, 1)
    }

    func testFailedEndedEventAttemptsCancellationAndReportsFailure() {
        let controller = controller { $0.phase != .ended }
        startMovement(controller)
        var failures = 0
        controller.onFailure = { _ in failures += 1 }

        controller.drag(by: 120, modifiers: .maskAlternate, at: 0.03)
        controller.release(at: 0.04)

        XCTAssertEqual(frames.map(\.phase), [.began, .changed, .ended, .cancelled])
        XCTAssertEqual(frames.last?.progress, frames.dropLast().last?.progress)
        XCTAssertEqual(frames.last?.velocity, 0)
        XCTAssertEqual(failures, 1)
        XCTAssertFalse(controller.hasSession)
        XCTAssertNil(controller.capturedButton)
    }

    func testStopCancelsOnceAndClearsInputOwnership() {
        let controller = controller()
        var endCount = 0
        controller.onSessionEnded = { endCount += 1 }
        startMovement(controller)
        controller.stop()
        controller.stop()
        controller.release(at: 0.05)

        XCTAssertEqual(frames.map(\.phase), [.began, .cancelled])
        XCTAssertNil(controller.capturedButton)
        XCTAssertEqual(endCount, 1)
    }

    func testWheelInterpolatesAndSettlesOnlyOncePerHold() throws {
        let controller = controller()
        controller.arm(button: .center, modifiers: .maskAlternate, origin: .zero,
                       pointsPerUnit: 200, at: 0, action: .wheel)
        controller.scroll(by: 0.6, at: 0.01)
        controller.flush(at: 0.02)
        XCTAssertEqual(frames.first?.phase, .began)
        XCTAssertLessThan(try XCTUnwrap(frames.first?.progress), 0.6)
        for tick in 3...45 { controller.flush(at: Double(tick) / 100) }

        XCTAssertEqual(frames.last?.phase, .ended)
        let count = frames.count
        controller.scroll(by: 0.9, at: 0.46)
        controller.flush(at: 0.47)
        controller.release(at: 0.48)
        XCTAssertEqual(frames.count, count)
    }

    func testSmallReverseWheelMovementCancels() {
        let controller = controller()
        controller.arm(button: .center, modifiers: .maskAlternate, origin: .zero,
                       pointsPerUnit: 200, at: 0, action: .wheel)
        controller.scroll(by: 0.4, at: 0.01)
        controller.flush(at: 0.02)
        controller.scroll(by: -0.5, at: 0.04)
        for tick in 5...45 { controller.flush(at: Double(tick) / 100) }
        XCTAssertEqual(frames.last?.phase, .cancelled)
        XCTAssertLessThan(frames.last?.progress ?? 0, 0)
    }

    func testButtonAnimationSurvivesQuickReleaseAndPostsAllPhases() {
        let controller = controller()
        controller.arm(button: .left, modifiers: .maskAlternate, origin: .zero,
                       pointsPerUnit: 200, at: 0, action: .right, duration: 0.20)
        controller.release(at: 0.01)
        controller.updateModifiers([])
        for time in [0.016, 0.09, 0.21, 0.23] { controller.flush(at: time) }

        XCTAssertEqual(frames.map(\.phase), [.began, .changed, .changed, .ended])
        XCTAssertEqual(frames.last?.progress, -0.82)
        XCTAssertFalse(controller.hasSession)
        XCTAssertNil(controller.capturedButton)
    }

    func testEarlyWheelReleaseLetsProgressSettleBeforeCommit() throws {
        let controller = controller()
        controller.arm(button: .center, modifiers: .maskAlternate, origin: .zero,
                       pointsPerUnit: 200, at: 0, action: .wheel)
        controller.scroll(by: 0.65, at: 0.01)
        controller.flush(at: 0.02)
        XCTAssertLessThan(try XCTUnwrap(frames.last?.progress), 0.38)
        controller.release(at: 0.025)
        XCTAssertEqual(frames.last?.phase, .began)
        XCTAssertNil(controller.capturedButton)

        for tick in 3...45 { controller.flush(at: Double(tick) / 100) }
        XCTAssertEqual(frames.last?.phase, .ended)
        XCTAssertEqual(try XCTUnwrap(frames.last?.progress), 0.65, accuracy: 0.001)
        XCTAssertFalse(controller.hasSession)
    }

    func testWheelLimitsCatchUpAfterDelayedFrame() throws {
        var wheel = WheelSwipe()
        wheel.add(delta: 10, at: 0)
        let first = try XCTUnwrap(wheel.frame(at: 0.008))
        let delayed = try XCTUnwrap(wheel.frame(at: 0.12))
        XCTAssertLessThanOrEqual(abs(delayed.progress - first.progress), 0.0751)
        XCTAssertEqual(delayed.phase, .changed)
    }

    func testContinuousWheelOnlyCommitsOnceAtEitherFrameRate() {
        for rate in [60, 120] {
            frames.removeAll()
            let controller = controller()
            controller.arm(button: .center, modifiers: .maskAlternate, origin: .zero,
                           pointsPerUnit: 200, at: 0, action: .wheel)
            for tick in 1...rate {
                let time = Double(tick) / Double(rate)
                controller.scroll(by: 0.2, at: time)
                controller.flush(at: time)
            }
            XCTAssertFalse(frames.contains { $0.phase == .ended || $0.phase == .cancelled })
            for tick in (rate + 1)...(rate * 2) {
                controller.flush(at: Double(tick) / Double(rate))
            }

            XCTAssertEqual(frames.filter { $0.phase == .ended }.count, 1)
            XCTAssertEqual(frames.last?.progress, 0.84)
            XCTAssertEqual(controller.capturedButton, .center)
            let sent = frames.count
            controller.scroll(by: 0.8, at: 2.01)
            controller.flush(at: 2.05)
            XCTAssertEqual(frames.count, sent)
            controller.release(at: 2.10)
            XCTAssertNil(controller.capturedButton)
        }
    }

    func testEarlyWheelReleaseWithSmallInputSettlesBeforeCancelling() throws {
        let controller = controller()
        controller.arm(button: .center, modifiers: .maskAlternate, origin: .zero,
                       pointsPerUnit: 200, at: 0, action: .wheel)
        controller.scroll(by: -0.15, at: 0.01)
        controller.release(at: 0.013)
        for tick in 1...24 { controller.flush(at: Double(tick) / 60) }

        XCTAssertEqual(frames.first?.phase, .began)
        XCTAssertEqual(frames.last?.phase, .cancelled)
        XCTAssertEqual(try XCTUnwrap(frames.last?.progress), -0.15, accuracy: 0.001)
        XCTAssertFalse(controller.hasSession)
    }

    func testPreciseWheelUsesPixelsAndIgnoresSmallCrossAxisDelta() throws {
        let precise = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                           wheelCount: 2, wheel1: 100, wheel2: 1, wheel3: 0))
        let steps = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line,
                                         wheelCount: 2, wheel1: 3, wheel2: 0, wheel3: 0))
        XCTAssertEqual(WheelInput.progress(for: precise), 0.4, accuracy: 0.001)
        XCTAssertEqual(WheelInput.progress(for: steps), 0.6, accuracy: 0.001)
    }

    func testBindingResolutionDistinguishesSidesAndRejectsConflicts() {
        let left = SwipeBinding(action: .left, sidedKeys: [58])
        let right = SwipeBinding(action: .right, sidedKeys: [61])
        let either = SwipeBinding(action: .wheel)
        let resolver = BindingResolver(bindings: [left, right])

        XCTAssertFalse(left.conflicts(with: right))
        XCTAssertTrue(left.conflicts(with: either))
        XCTAssertEqual(resolver.resolve(button: .center, flags: .maskAlternate, isKeyDown: { $0 == 58 })?.action, .left)
        XCTAssertNil(resolver.resolve(button: .center, flags: .maskAlternate, isKeyDown: { _ in true }))
    }

    func testOrdinaryKeyChordAndBindingSerialization() throws {
        let rule = SwipeBinding(action: .wheel, modifiers: 0, ordinaryKey: 0, ordinaryKeyName: "A", reversed: true)
        let encoded = try JSONEncoder().encode([rule])
        let persisted = try JSONDecoder().decode([SwipeBinding].self, from: encoded)
        XCTAssertEqual(persisted, [rule])
        let resolver = BindingResolver(bindings: persisted)
        XCTAssertNil(resolver.resolve(button: .center, flags: [], isKeyDown: { _ in false }))
        XCTAssertEqual(resolver.resolve(button: .center, flags: [], isKeyDown: { $0 == 0 }), rule)
    }

    func testOrdinaryKeyOnOppositeModifierDoesNotBlockMatchingBinding() {
        let left = SwipeBinding(action: .drag, sidedKeys: [58])
        let rightWithA = SwipeBinding(action: .right, sidedKeys: [61], ordinaryKey: 0)
        let leftWithB = SwipeBinding(action: .left, sidedKeys: [58], ordinaryKey: 11)
        let resolver = BindingResolver(bindings: [left, rightWithA, leftWithB])

        let leftWithAPressed: Set<UInt16> = [58, 0]
        XCTAssertEqual(resolver.resolve(button: .center, flags: .maskAlternate,
                                        isKeyDown: leftWithAPressed.contains), left)
        let leftWithABPressed: Set<UInt16> = [58, 0, 11]
        XCTAssertEqual(resolver.resolve(button: .center, flags: .maskAlternate,
                                        isKeyDown: leftWithABPressed.contains), leftWithB)
    }

    func testTwoApplicableOrdinaryKeyBindingsDoNotConsumeTheClick() {
        let leftWithA = SwipeBinding(action: .left, sidedKeys: [58], ordinaryKey: 0)
        let leftWithB = SwipeBinding(action: .right, sidedKeys: [58], ordinaryKey: 11)
        let resolver = BindingResolver(bindings: [leftWithA, leftWithB])

        let pressed: Set<UInt16> = [58, 0, 11]
        XCTAssertNil(resolver.resolve(button: .center, flags: .maskAlternate, isKeyDown: pressed.contains))
    }

    func testSideButtonsResolveOnlyWithRegisteredModifier() throws {
        let resolver = BindingResolver(bindings: SwipeBinding.defaults)
        let back = try XCTUnwrap(CGMouseButton(rawValue: 3))
        let forward = try XCTUnwrap(CGMouseButton(rawValue: 4))
        let keyState: (UInt16) -> Bool = { _ in false }

        XCTAssertEqual(resolver.resolve(button: back, flags: .maskAlternate, isKeyDown: keyState)?.action, .left)
        XCTAssertEqual(resolver.resolve(button: forward, flags: .maskAlternate, isKeyDown: keyState)?.action, .right)
        for button in [CGMouseButton.left, .right, .center, back, forward] {
            XCTAssertNil(resolver.resolve(button: button, flags: [], isKeyDown: keyState))
        }
        XCTAssertNil(resolver.resolve(button: back, flags: [.maskAlternate, .maskShift], isKeyDown: keyState))
    }

    func testRepeatedMixedGesturesLeaveNoHeldButtonOrOpenGesture() {
        var events: [DragGesture.Phase] = []
        let controller = GestureController(retryLegacyTerminal: false) { frame, _ in
            events.append(frame.phase)
            return frame.progress.isFinite && frame.velocity.isFinite
        }

        for index in 0..<2_000 {
            events.removeAll(keepingCapacity: true)
            let start = Double(index)
            let action = SwipeAction.allCases[index % SwipeAction.allCases.count]
            let interrupted = index % 3 == 0
            controller.arm(button: .center, modifiers: .maskAlternate, origin: .zero,
                           pointsPerUnit: 200, at: start, action: action, duration: 0.15)
            switch action {
            case .drag:
                controller.drag(by: 120, modifiers: .maskAlternate, at: start + 0.01)
            case .wheel:
                controller.scroll(by: 0.8, at: start + 0.01)
            case .left, .right:
                break
            }
            controller.flush(at: start + 0.02)
            if interrupted {
                controller.stop()
            } else {
                if action == .left || action == .right { controller.release(at: start + 0.023) }
                for tick in 3...45 { controller.flush(at: start + Double(tick) / 100) }
                controller.release(at: start + 0.46)
            }

            XCTAssertEqual(events.first, .began)
            XCTAssertEqual(events.filter { $0 == .ended || $0 == .cancelled }.count, 1)
            XCTAssertEqual(events.last, interrupted ? .cancelled : .ended)
            XCTAssertFalse(controller.hasSession)
            XCTAssertNil(controller.capturedButton)
        }
    }
}
