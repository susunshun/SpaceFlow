import CoreGraphics
import Foundation

/// Owns the lifecycle of one drag. The event tap, frame timer and recovery
/// callbacks call this controller on the main run loop.
final class GestureController {
    private enum Motion {
        case drag(DragGesture)
        case wheel(WheelSwipe)
        case button(ButtonSwipe)
    }
    private struct Session {
        let origin: CGPoint
        let modifiers: CGEventFlags
        let startedAt: TimeInterval
        var motion: Motion
        var lastDelivered: DragGesture.Frame?
    }

    private let post: (DragGesture.Frame, CGPoint) -> Bool
    private let retryLegacyTerminal: Bool
    private var session: Session?
    private var terminalRetry: DispatchWorkItem?

    private(set) var capturedButton: CGMouseButton?
    var hasSession: Bool { session != nil }
    var onSessionEnded: (() -> Void)?
    var onFailure: ((String) -> Void)?

    init(retryLegacyTerminal: Bool, post: @escaping (DragGesture.Frame, CGPoint) -> Bool) {
        self.retryLegacyTerminal = retryLegacyTerminal
        self.post = post
    }

    func arm(button: CGMouseButton, modifiers: CGEventFlags, origin: CGPoint,
             pointsPerUnit: Double, at time: TimeInterval, action: SwipeAction = .drag,
             duration: TimeInterval = 0.28, tuning: MotionTuning = MotionTuning()) {
        guard capturedButton == nil, session == nil else { return }
        terminalRetry?.cancel()
        let motion: Motion = switch action {
        case .drag: .drag(DragGesture(pointsPerUnit: pointsPerUnit, now: time, tuning: tuning))
        case .wheel: .wheel(WheelSwipe())
        case .left, .right: .button(ButtonSwipe(direction: action == .left ? 1 : -1, duration: duration, start: time))
        }
        session = Session(origin: origin, modifiers: modifiers, startedAt: time, motion: motion)
        capturedButton = button
    }

    func updateModifiers(_ modifiers: CGEventFlags) {
        guard let session, modifiers != session.modifiers else { return }
        if case .button = session.motion { return }
        cancel()
    }

    func drag(by delta: Double, modifiers: CGEventFlags, at time: TimeInterval) {
        updateModifiers(modifiers)
        guard case .drag(var motion) = session?.motion else { return }
        motion.add(delta: delta, at: time)
        session?.motion = .drag(motion)
    }

    func scroll(by delta: Double, at time: TimeInterval) {
        guard case .wheel(var motion) = session?.motion else { return }
        motion.add(delta: delta, at: time)
        session?.motion = .wheel(motion)
    }

    private func nextFrame(at time: TimeInterval) -> DragGesture.Frame? {
        guard let session else { return nil }
        switch session.motion {
        case .drag(var motion):
            let frame = motion.frame(at: time)
            self.session?.motion = .drag(motion)
            return frame
        case .wheel(var motion):
            let frame = motion.frame(at: time)
            if motion.finishesWithoutEvents {
                endSession()
            } else {
                self.session?.motion = .wheel(motion)
            }
            return frame
        case .button(var motion):
            let frame = motion.frame(at: time, lastProgress: session.lastDelivered?.progress)
            self.session?.motion = .button(motion)
            return frame
        }
    }

    func flush(at time: TimeInterval) {
        guard let frame = nextFrame(at: time), let origin = session?.origin else { return }
        if frame.phase == .ended || frame.phase == .cancelled {
            endSession()
            postTerminal(frame, origin: origin)
        } else if post(frame, origin) {
            session?.lastDelivered = frame
        } else {
            cancel()
            onFailure?("イベントの生成に失敗しました。")
        }
    }

    func release(at time: TimeInterval) {
        capturedButton = nil
        guard let current = session else { return }
        switch current.motion {
        case .drag(var motion):
            endSession()
            // An Armed-only click must never emit a terminal event without a Began.
            guard let last = current.lastDelivered else { return }
            if let pending = motion.frame(at: time), !post(pending, current.origin) {
                postTerminal(cancellation(for: last), origin: current.origin)
                onFailure?("イベントの生成に失敗しました。")
                return
            }
            if let terminal = motion.finish(at: time, cancel: false) {
                postTerminal(terminal, origin: current.origin)
            }
        case .wheel(var motion):
            motion.finishInput()
            if motion.finishesWithoutEvents {
                endSession()
            } else {
                session?.motion = .wheel(motion)
            }
        case .button:
            break
        }
    }

    func cancel() {
        guard let current = session else { return }
        endSession()
        // With the button still held, consume its eventual up even after cancellation.
        if let last = current.lastDelivered {
            postTerminal(cancellation(for: last), origin: current.origin)
        }
    }

    func loseButton() {
        cancel()
        capturedButton = nil
    }

    func checkRecovery(at time: TimeInterval, isButtonPressed: (CGMouseButton) -> Bool) {
        if let capturedButton, !isButtonPressed(capturedButton) {
            loseButton()
        } else if let session, time - session.startedAt >= 20 {
            cancel()
        }
    }

    func stop() {
        terminalRetry?.cancel()
        terminalRetry = nil
        let current = session
        capturedButton = nil
        if current != nil { endSession() }
        if let current, let last = current.lastDelivered {
            _ = post(cancellation(for: last), current.origin)
        }
    }

    private func endSession() {
        session = nil
        onSessionEnded?()
    }

    private func cancellation(for frame: DragGesture.Frame) -> DragGesture.Frame {
        .init(phase: .cancelled, progress: frame.progress, velocity: 0)
    }

    private func postTerminal(_ frame: DragGesture.Frame, origin: CGPoint) {
        terminalRetry?.cancel()
        let submitted = post(frame, origin)
        if !submitted {
            _ = post(cancellation(for: frame), origin)
            onFailure?("終了イベントの生成に失敗しました。")
            return
        }

        // Retry a legacy terminal once while the monitor stays enabled.
        guard retryLegacyTerminal else { return }
        let post = self.post
        let work = DispatchWorkItem { _ = post(frame, origin) }
        terminalRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200), execute: work)
    }

    deinit { terminalRetry?.cancel() }
}
