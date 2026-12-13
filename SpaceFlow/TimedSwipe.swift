import CoreGraphics
import Foundation

enum WheelInput {
    static func progress(for event: CGEvent) -> Double {
        let precise = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let vertical: Double
        let horizontal: Double
        if precise {
            vertical = pixels(in: event, points: .scrollWheelEventPointDeltaAxis1, fractional: .scrollWheelEventFixedPtDeltaAxis1)
            horizontal = pixels(in: event, points: .scrollWheelEventPointDeltaAxis2, fractional: .scrollWheelEventFixedPtDeltaAxis2)
        } else {
            vertical = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            horizontal = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
        }
        let delta = abs(horizontal) > abs(vertical) ? horizontal : vertical
        return delta * (precise ? 0.004 : 0.20)
    }

    private static func pixels(in event: CGEvent, points: CGEventField, fractional: CGEventField) -> Double {
        let pixels = event.getIntegerValueField(points)
        if pixels != 0 { return Double(pixels) }
        // Keep subpixel updates which the integral point field rounded down.
        return event.getDoubleValueField(fractional) * 10
    }
}

struct WheelSwipe {
    private static let idleTimeout = 0.18
    private static let frameIntervalLimit = 1.0 / 60
    private static let progressPerSecond = 4.5
    private static let snapDistance = 0.008

    private var target = 0.0
    private var displayed = 0.0
    private var lastInput: TimeInterval?
    private var lastTick: TimeInterval?
    private var began = false
    private var finishing = false

    var finishesWithoutEvents: Bool { finishing && !began && abs(target) < 0.0001 }

    mutating func add(delta: Double, at time: TimeInterval) {
        guard !finishing, delta.isFinite, delta != 0 else { return }
        if let lastInput, time - lastInput >= Self.idleTimeout {
            finishInput()
            return
        }
        target = min(max(target + delta, -0.84), 0.84)
        lastInput = time
    }

    mutating func finishInput() { finishing = true }

    mutating func frame(at time: TimeInterval) -> DragGesture.Frame? {
        guard let lastInput else { return nil }
        if time - lastInput >= Self.idleTimeout { finishInput() }

        let previous = lastTick ?? time - 1 / 120
        lastTick = time
        let interval = min(max(time - previous, 0), Self.frameIntervalLimit)
        let difference = target - displayed
        if abs(difference) < 0.0001 {
            guard finishing, began else { return nil }
            return .init(phase: abs(target) >= 0.38 ? .ended : .cancelled, progress: displayed, velocity: 0)
        }

        let limit = Self.progressPerSecond * interval
        guard limit > 0 else { return nil }
        let step = difference * (1 - exp(-interval / 0.035))
        let phase: DragGesture.Phase = began ? .changed : .began
        began = true
        // Finishing uses the same rate limit. A late frame never catches up in a single jump.
        if abs(difference) <= Self.snapDistance && abs(difference) <= limit {
            displayed = target
        } else {
            displayed += min(max(step, -limit), limit)
        }
        return .init(phase: phase, progress: displayed, velocity: 0)
    }
}

struct ButtonSwipe {
    let direction: Double
    let duration: TimeInterval
    let start: TimeInterval
    private var began = false

    init(direction: Double, duration: TimeInterval, start: TimeInterval) {
        self.direction = direction
        self.duration = min(max(duration, 0.12), 0.8)
        self.start = start
    }

    mutating func frame(at time: TimeInterval, lastProgress: Double?) -> DragGesture.Frame? {
        let remaining = max(0, 1 - (time - start) / duration)
        let goal = direction * 0.82
        // A delayed callback must still publish Began, then the final position, then Ended.
        let progress = goal * max(0.01, 1 - pow(remaining, 2))
        if !began {
            began = true
            return .init(phase: .began, progress: direction * min(abs(progress), 0.12), velocity: 0)
        }
        if remaining == 0, lastProgress == goal {
            return .init(phase: .ended, progress: goal, velocity: 0)
        }
        return .init(phase: .changed, progress: progress, velocity: 0)
    }
}
