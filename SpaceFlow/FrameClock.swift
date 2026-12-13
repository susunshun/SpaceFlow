import AppKit
import QuartzCore

/// Supplies at most one flush per clock callback. Runs on the same run loop as the event tap.
final class FrameClock {
    private final class DisplayLinkTarget: NSObject {
        let callback: () -> Void

        init(callback: @escaping () -> Void) {
            self.callback = callback
        }

        @objc func tick(_ sender: CADisplayLink) {
            callback()
        }
    }

    private let callback: (TimeInterval) -> Void
    private var timer: Timer?
    private var displayLink: CADisplayLink?
    private var lastTick = 0.0

    init(callback: @escaping (TimeInterval) -> Void) {
        self.callback = callback
    }

    @discardableResult
    func start(_ cadence: FrameCadence, displayID: CGDirectDisplayID) -> FrameCadence {
        stop()
        lastTick = ProcessInfo.processInfo.systemUptime

        if cadence == .display, let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        }) {
            let target = DisplayLinkTarget { [weak self] in self?.tick() }
            let link = screen.displayLink(target: target, selector: #selector(DisplayLinkTarget.tick(_:)))
            let cap = Float(min(max(screen.maximumFramesPerSecond, 1), 120))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(cap, 60), maximum: cap, preferred: cap)
            link.add(to: .main, forMode: .common)
            displayLink = link
            return .display
        }

        let fixed = cadence == .display ? .fixed120 : cadence
        startTimer(fixed)
        return fixed
    }

    /// A screen can cease updating before the screen configuration notification arrives.
    /// Keep a held drag responsive if the requested display link stops calling back.
    func recoverIfStalled(at time: TimeInterval) -> Bool {
        guard let displayLink, time - lastTick >= 0.25 else { return false }
        displayLink.invalidate()
        self.displayLink = nil
        startTimer(.fixed120)
        return true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    private func startTimer(_ cadence: FrameCadence) {
        let timer = Timer(timeInterval: 1 / cadence.timerRate, repeats: true) { [weak self] _ in
            self?.tick()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tick() {
        let time = ProcessInfo.processInfo.systemUptime
        lastTick = time
        callback(time)
    }

    deinit { stop() }
}
