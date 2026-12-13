import Foundation

struct DragGesture {
    enum Phase: Equatable {
        case began, changed, ended, cancelled
    }

    struct Frame: Equatable {
        let phase: Phase
        let progress: Double
        let velocity: Double
    }

    private let pointsPerUnit: Double
    private let deadZone: Double
    private let commitDistance: Double
    private var distance = 0.0
    private var lastSample: TimeInterval?
    private var lastFrameTime: TimeInterval
    private var sentProgress: Double?
    private var velocity = 0.0

    init(pointsPerUnit: Double, now: TimeInterval, tuning: MotionTuning = MotionTuning()) {
        self.pointsPerUnit = pointsPerUnit
        deadZone = min(max(tuning.dragDeadZone, 0), 30)
        commitDistance = min(max(tuning.commitDistance, 0.20), 0.8)
        lastFrameTime = now
    }

    mutating func add(delta: Double, at time: TimeInterval) {
        guard delta != 0 else { return }
        // Retain only position and timing, so the event queue never grows with polling rate.
        let next = min(max(distance + delta, -pointsPerUnit - deadZone), pointsPerUnit + deadZone)
        guard next != distance else { return }
        distance = next
        lastSample = time
    }

    mutating func frame(at time: TimeInterval) -> Frame? {
        let magnitude = max(0, abs(distance) - deadZone) / pointsPerUnit
        let progress = distance < 0 ? -magnitude : magnitude
        if let previous = sentProgress {
            guard previous != progress else { return nil }
            let interval = max(time - lastFrameTime, 1.0 / 120)
            velocity = (progress - previous) / interval
            sentProgress = progress
            lastFrameTime = time
            return Frame(phase: .changed, progress: progress, velocity: 0)
        }

        guard progress != 0 else { return nil }
        sentProgress = progress
        lastFrameTime = time
        return Frame(phase: .began, progress: progress, velocity: 0)
    }

    func finish(at time: TimeInterval, cancel: Bool) -> Frame? {
        guard let progress = sentProgress else { return nil }
        let hasRecentVelocity = time - lastFrameTime < 0.075 && lastSample.map { time - $0 < 0.075 } == true
        let freshVelocity = hasRecentVelocity ? velocity : 0
        let movingOutward = progress * freshVelocity > 0
        let commit = !cancel && (abs(progress) >= commitDistance ||
            (abs(progress) >= 0.09 && movingOutward && abs(freshVelocity) >= 1.6))
        // Use the same sign convention for exit velocity and progress. An inward
        // velocity can produce a visible bounce when committing a long drag.
        let exitVelocity = commit && movingOutward ? min(max(freshVelocity, -4), 4) : 0
        return Frame(phase: commit ? .ended : .cancelled, progress: progress, velocity: exitVelocity)
    }
}
