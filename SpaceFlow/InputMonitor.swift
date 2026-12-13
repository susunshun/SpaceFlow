import AppKit
import ApplicationServices
import os

final class InputMonitor {
    private static let logger = Logger(subsystem: "local.spaceflow.spike", category: "spike")
    private static let emergencyModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift]

    let backend: GestureBackend
    var onStop: ((String?) -> Void)?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var healthTimer: Timer?
    private let gesture: GestureController
    private let frameClock: FrameClock
    private var preferences = AppPreferences()
    private var resolver = BindingResolver(bindings: [])
    private var activeBinding: SwipeBinding?

    init(backend: GestureBackend) {
        self.backend = backend
        let gesture = GestureController(retryLegacyTerminal: backend == .legacy, post: backend.post)
        self.gesture = gesture
        let clock = FrameClock { [weak gesture] time in gesture?.flush(at: time) }
        frameClock = clock
        gesture.onSessionEnded = { [weak clock] in clock?.stop() }
        gesture.onFailure = { [weak self] reason in
            // A tap or timer callback can be in progress. Invalidate the tap
            // after the callback has returned.
            Self.logger.error("\(reason, privacy: .public)")
            guard let currentTap = self?.tap else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.tap === currentTap else { return }
                self.stop(reason)
            }
        }
    }

    func start(preferences: AppPreferences, bindings: [SwipeBinding]) -> Bool {
        if tap != nil { return true }
        guard PermissionManager.status().isReady else { return false }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                                    .otherMouseDown, .otherMouseUp, .otherMouseDragged,
                                    .flagsChanged, .keyDown, .keyUp, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            let monitor = Unmanaged<InputMonitor>.fromOpaque(context!).takeUnretainedValue()
            return monitor.receive(type, event) ? Unmanaged.passUnretained(event) : nil
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                            options: .defaultTap, eventsOfInterest: mask,
                                            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        else { return false }

        tap = port
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        self.preferences = preferences
        resolver = BindingResolver(bindings: bindings)
        let health = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.checkHealth()
        }
        RunLoop.main.add(health, forMode: .common)
        healthTimer = health
        if preferences.debugLogging {
            Self.logger.info("Event tap enabled (\(preferences.cadence.title, privacy: .public))")
        }
        return true
    }

    func stop(_ reason: String? = nil) {
        gesture.stop()
        activeBinding = nil
        frameClock.stop()
        healthTimer?.invalidate()
        healthTimer = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        onStop?(reason)
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.tap === tap else { return }
                    self.recoverTap(tap)
                }
            }
        case .flagsChanged:
            checkHeldBinding(event.flags)
        case .keyUp:
            if let binding = activeBinding,
               binding.action == .drag || binding.action == .wheel,
               let key = binding.ordinaryKey,
               event.getIntegerValueField(.keyboardEventKeycode) == key {
                gesture.cancel()
            }
        case .keyDown:
            guard event.getIntegerValueField(.keyboardEventKeycode) == 53 else { return true }
            if event.flags.intersection(SwipeBinding.modifierMask) == Self.emergencyModifiers {
                if let tap {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.tap === tap else { return }
                        self.stop("緊急停止しました。")
                    }
                }
                return false
            }
            if gesture.hasSession {
                gesture.cancel()
                return false
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard let button = button(for: type, event: event) else { return true }
            if gesture.capturedButton == button {
                gesture.loseButton()
                activeBinding = nil
            }
            guard !gesture.hasSession, gesture.capturedButton == nil,
                  let binding = resolver.resolve(button: button, flags: event.flags, isKeyDown: Self.isKeyDown)
            else { return true }

            let origin = event.location
            var display = CGMainDisplayID()
            var count: UInt32 = 0
            CGGetDisplaysWithPoint(origin, 1, &display, &count)
            let width = CGDisplayBounds(display).width
            // Initial experimental calibration: full progress after ~65% of the display width.
            activeBinding = binding
            let sensitivity = min(max(binding.sensitivity, 0.25), 3)
            let dragScale = min(max(preferences.motion.dragSensitivity, 0.25), 3)
            gesture.arm(button: button, modifiers: binding.flags, origin: origin,
                        pointsPerUnit: max(200, width * 0.65) / (dragScale * sensitivity), at: now,
                        action: binding.action, duration: binding.animationDuration, tuning: preferences.motion)
            let cadence = preferences.cadence
            if frameClock.start(cadence, displayID: display) != cadence, preferences.debugLogging {
                Self.logger.info("No matching display link; using a fixed 120 Hz clock")
            }
            return false
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard let button = button(for: type, event: event), gesture.capturedButton == button else { return true }
            gesture.release(at: now)
            activeBinding = nil
            return false
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard let button = button(for: type, event: event), gesture.capturedButton == button else { return true }
            checkHeldBinding(event.flags)
            let direction = activeBinding?.reversed == true ? -1.0 : 1.0
            gesture.drag(by: direction * Double(event.getIntegerValueField(.mouseEventDeltaX)),
                         modifiers: event.flags.intersection(SwipeBinding.modifierMask), at: now)
            return false
        case .scrollWheel:
            guard gesture.capturedButton != nil, let binding = activeBinding, binding.action == .wheel else { return true }
            checkHeldBinding(event.flags)
            if event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 {
                let progress = WheelInput.progress(for: event)
                let direction = binding.reversed ? -1.0 : 1.0
                let wheelScale = min(max(preferences.motion.wheelSensitivity, 0.25), 3)
                gesture.scroll(by: direction * progress * min(max(binding.sensitivity, 0.25), 3) * wheelScale, at: now)
            }
            return false
        default:
            break
        }
        // Synthetic types 29 and 30 are outside the event tap's mask.
        return true
    }

    private func button(for type: CGEventType, event: CGEvent) -> CGMouseButton? {
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            return .left
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged:
            return .right
        default:
            guard let number = UInt32(exactly: event.getIntegerValueField(.mouseEventButtonNumber)) else { return nil }
            return CGMouseButton(rawValue: number)
        }
    }

    private static func isKeyDown(_ key: UInt16) -> Bool {
        CGEventSource.keyState(.hidSystemState, key: key)
    }

    private func checkHeldBinding(_ flags: CGEventFlags) {
        guard gesture.hasSession, let binding = activeBinding,
              binding.action == .drag || binding.action == .wheel else { return }
        gesture.updateModifiers(flags.intersection(SwipeBinding.modifierMask))
        if !binding.matchesSides(isKeyDown: Self.isKeyDown) {
            gesture.cancel()
        }
    }

    private func checkHealth() {
        guard PermissionManager.status().isReady else {
            stop("アクセシビリティ、入力監視、またはイベント送信の許可が失われました。")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        gesture.checkRecovery(at: now) { CGEventSource.buttonState(.hidSystemState, button: $0) }
        if gesture.capturedButton == nil { activeBinding = nil }
        if frameClock.recoverIfStalled(at: now) {
            Self.logger.error("Display link stopped; using a fixed 120 Hz clock for this drag")
        }
        if let tap, !CFMachPortIsValid(tap) || !CGEvent.tapIsEnabled(tap: tap) {
            recoverTap(tap)
        }
    }

    private func recoverTap(_ port: CFMachPort) {
        guard CFMachPortIsValid(port) else {
            stop("入力監視を再開できませんでした。")
            return
        }
        guard !CGEvent.tapIsEnabled(tap: port) else { return }
        guard PermissionManager.status().isReady else {
            stop("入力イベントの権限が失われました。")
            return
        }
        gesture.cancel()
        CGEvent.tapEnable(tap: port, enable: true)
        if !CGEvent.tapIsEnabled(tap: port) { stop("入力監視を再開できませんでした。") }
    }

    deinit {
        frameClock.stop()
        healthTimer?.invalidate()
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
    }
}
