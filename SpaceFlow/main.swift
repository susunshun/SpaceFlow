import AppKit
import ApplicationServices
import SwiftUI

final class SpaceFlowApp: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var status: NSMenuItem!
    private var toggle: NSMenuItem!
    private var monitor: InputMonitor?
    private var issue: String?
    private let settings = SettingsModel()
    private var running = false
    private var cadenceMenu: NSMenu!
    private var settingsWindow: NSWindow?
    private var recordingBinding = false
    private var suspension = MonitorSuspension()
    private var displayReconfiguration: DispatchWorkItem?
    private static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    func applicationWillFinishLaunching(_ notification: Notification) {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(sessionChanged(_:)), name: name, object: nil)
        }
        for name in [Self.screenLocked, Self.screenUnlocked] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(sessionChanged(_:)),
                                                                 name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displayConfigurationChanged(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let backend = GestureBackend.current {
            issue = backend.validationError()
            if issue == nil {
                let monitor = InputMonitor(backend: backend)
                monitor.onStop = { [weak self] reason in
                    guard let self else { return }
                    running = false
                    if reason != nil {
                        settings.preferences.enabled = false
                        SettingsStore.savePreferences(settings.preferences)
                    }
                    refreshStatus(reason)
                }
                self.monitor = monitor
            }
        } else {
            issue = "このmacOSのバージョンには対応していません。"
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "SpaceFlow"
        menu = NSMenu()
        statusItem.menu = menu

        status = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Escでキャンセル / ⌃⌥⇧Escで緊急停止", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        toggle = add("検証を開始", #selector(toggleMonitor))
        add("設定…", #selector(openSettings))
        add("権限を要求", #selector(requestPermissions))
        let cadenceItem = menu.addItem(withTitle: "送信頻度", action: nil, keyEquivalent: "")
        cadenceMenu = NSMenu()
        cadenceItem.submenu = cadenceMenu
        for mode in FrameCadence.allCases {
            let item = cadenceMenu.addItem(withTitle: mode.title, action: #selector(selectCadence(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
        }
        menu.addItem(.separator())
        add("SpaceFlowを終了", #selector(quit))
        settings.compatibility = issue ?? "\(ProcessInfo.processInfo.operatingSystemVersionString) · \(monitor?.backend.rawValue ?? "")"
        refreshStatus(nil)
        startIfEnabled()

    }

    @discardableResult
    private func add(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func refreshStatus(_ reason: String?) {
        settings.permissions = PermissionManager.status()
        let waiting = settings.preferences.enabled && (recordingBinding || suspension.isSuspended)
        let idleStatus = suspension.isSuspended ? "画面・セッションの復帰待ち" : "割り当ての入力待ち"
        let runtime = reason ?? (running ? "有効" : waiting ? idleStatus : "停止中")
        settings.runtime = issue ?? runtime
        let cadence = settings.preferences.cadence
        status.title = issue ?? "\(cadence.title) · \(runtime)"
        statusItem.isVisible = settings.preferences.showMenuBarIcon
        for item in cadenceMenu.items {
            item.state = item.tag == cadence.rawValue ? .on : .off
        }
        toggle.title = running || waiting ? "すぐに無効化" : "有効にする"
        toggle.action = issue == nil ? #selector(toggleMonitor) : nil
    }

    @objc private func toggleMonitor() {
        var preferences = settings.preferences
        preferences.enabled = !(running || (preferences.enabled && (recordingBinding || suspension.isSuspended)))
        apply(preferences)
        if preferences.enabled, !recordingBinding, !suspension.isSuspended, !running, Self.consoleIsReady {
            showPermissions(note: settings.permissions.isReady ? settings.runtime : nil)
        }
    }

    @objc private func selectCadence(_ sender: NSMenuItem) {
        guard let selected = FrameCadence(rawValue: sender.tag), settings.preferences.cadence != selected else { return }
        var preferences = settings.preferences
        preferences.cadence = selected
        apply(preferences)
    }

    private func apply(_ preferences: AppPreferences) {
        let previous = settings.preferences
        settings.preferences = preferences
        SettingsStore.savePreferences(preferences)
        if running, previous != preferences { monitor?.stop() }
        startIfEnabled()
        if !preferences.enabled || recordingBinding || suspension.isSuspended { refreshStatus(nil) }
    }

    private func startIfEnabled() {
        guard settings.preferences.enabled, let monitor, !running else { return }
        let consoleReady = Self.consoleIsReady
        guard suspension.permitsMonitoring(enabled: settings.preferences.enabled, recordingBinding: recordingBinding,
                                           consoleReady: consoleReady) else {
            refreshStatus(consoleReady ? nil : "セッションの復帰待ち")
            return
        }
        running = monitor.start(preferences: settings.preferences, bindings: settings.bindings)
        let failure = PermissionManager.status().isReady ? "入力監視を開始できませんでした" : "入力権限が必要です"
        refreshStatus(running ? nil : failure)
    }

    @objc private func openSettings() {
        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let view = SettingsView(model: settings) { [weak self] in
            self?.apply($0)
        } captureBinding: { [weak self] binding in
            self?.captureBinding(binding)
        } saveBindings: { [weak self] updated in
            guard let self else { return }
            if running { monitor?.stop() }
            settings.bindings = updated
            settings.bindingRevision += 1
            SettingsStore.saveBindings(updated)
            startIfEnabled()
        } requestPermissions: { [weak self] in
            self?.requestPermissions()
        } quit: { [weak self] in
            self?.quit()
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "SpaceFlowの設定"
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 745, height: 545))
        window.center()
        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        settings.permissions = PermissionManager.status()
    }

    private func captureBinding(_ binding: SwipeBinding) -> SwipeBinding? {
        recordingBinding = true
        if running { monitor?.stop() }
        defer {
            recordingBinding = false
            startIfEnabled()
            if !settings.preferences.enabled { refreshStatus(nil) }
        }
        return BindingRecorder.capture(binding)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !settings.preferences.showMenuBarIcon || flag {
            openSettings()
        }
        return true
    }

    @objc private func requestPermissions() {
        PermissionManager.request()
        refreshStatus(nil)
        showPermissions()
    }

    private func showPermissions(note: String? = nil) {
        let appURL = Bundle.main.bundleURL
        let permissionRows = PermissionManager.status().rows.map { name, allowed in
            "\(name)　\(allowed ? "許可済み" : "未許可")"
        }

        let alert = NSAlert()
        alert.messageText = "SpaceFlowの入力権限"
        let instructions = note ?? """
        「プライバシーとセキュリティ」の「アクセシビリティ」と「入力監視」で、下記のアプリを許可してください。既にオンでも未許可と出る場合は、登録済みのSpaceFlowを一覧から削除し、このアプリを追加し直してください。設定を変更した後はアプリを再起動してください。
        """
        alert.informativeText = permissionRows.joined(separator: "\n") + "\n\n" + instructions + "\n\n" + appURL.path
        alert.addButton(withTitle: "閉じる")
        alert.addButton(withTitle: "このアプリをFinderに表示")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([appURL])
        }
    }

    private static var consoleIsReady: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey] as? Bool == true,
              session[kCGSessionLoginDoneKey] as? Bool == true else { return false }
        // The WindowServer reports this flag while the screen is locked.
        return (session["CGSSessionScreenIsLocked"] as? Bool) != true
    }

    @objc private func sessionChanged(_ notification: Notification) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.sessionChanged(notification) }
            return
        }

        let update: (MonitorSuspension.Reason, Bool)
        switch notification.name {
        case NSWorkspace.willSleepNotification: update = (.systemSleep, true)
        case NSWorkspace.didWakeNotification: update = (.systemSleep, false)
        case NSWorkspace.screensDidSleepNotification: update = (.displaysAsleep, true)
        case NSWorkspace.screensDidWakeNotification: update = (.displaysAsleep, false)
        case NSWorkspace.sessionDidResignActiveNotification: update = (.inactiveSession, true)
        case NSWorkspace.sessionDidBecomeActiveNotification: update = (.inactiveSession, false)
        case Self.screenLocked: update = (.screenLocked, true)
        case Self.screenUnlocked: update = (.screenLocked, false)
        default: return
        }
        updateSuspension(update.0, suspended: update.1)
    }

    private func updateSuspension(_ reason: MonitorSuspension.Reason, suspended: Bool) {
        suspension.update(reason, suspended: suspended)
        guard statusItem != nil else { return }

        if suspension.isSuspended {
            if running { monitor?.stop() }
            else { refreshStatus(nil) }
        } else {
            // Let WindowServer publish the resumed console state before reopening the tap.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                guard let self, !suspension.isSuspended else { return }
                if settings.preferences.enabled { startIfEnabled() }
                else { refreshStatus(nil) }
            }
        }
    }

    @objc private func displayConfigurationChanged(_ notification: Notification) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.displayConfigurationChanged(notification) }
            return
        }
        updateSuspension(.displayConfiguration, suspended: true)
        displayReconfiguration?.cancel()
        let end = DispatchWorkItem { [weak self] in
            self?.updateSuspension(.displayConfiguration, suspended: false)
        }
        displayReconfiguration = end
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350), execute: end)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
    }
}

if CommandLine.arguments.dropFirst().first == "--probe-frame-clock" {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let display = CGMainDisplayID()
    let refresh = CGDisplayCopyDisplayMode(display)?.refreshRate ?? 0
    print("Display mode: \(refresh) Hz (0 = unspecified)")
    var failed = false
    for cadence in FrameCadence.allCases {
        var samples: [TimeInterval] = []
        let clock = FrameClock { samples.append($0) }
        let actual = clock.start(cadence, displayID: display)
        RunLoop.main.run(until: Date().addingTimeInterval(0.75))
        clock.stop()

        let gaps = zip(samples, samples.dropFirst()).map { ($1 - $0) * 1_000 }
        guard let maxGap = gaps.max(), actual == cadence else {
            print("\(cadence.title): no matching frame clock")
            failed = true
            continue
        }
        let average = gaps.reduce(0, +) / Double(gaps.count)
        print("\(cadence.title): \(samples.count) callbacks, " +
              String(format: "mean %.2f ms, max %.2f ms", average, maxGap))
    }
    exit(failed ? 1 : 0)
}

if CommandLine.arguments.dropFirst().first == "--probe" {
    let version = ProcessInfo.processInfo.operatingSystemVersionString
    print(version)
    print("Input Monitoring: \(CGPreflightListenEventAccess())")
    print("Accessibility: \(AXIsProcessTrusted())")
    print("Event posting: \(CGPreflightPostEventAccess())")
    // Also exercise the legacy encoder locally. Only the selected backend can post events.
    if let error = GestureBackend.legacy.validationError() {
        print("Legacy encoding: \(error)")
        if GestureBackend.current == .legacy { exit(1) }
    } else {
        print("Legacy encoding: Began / Changed / Ended / Cancelled OK")
    }
    guard let backend = GestureBackend.current else {
        print("Unsupported macOS")
        exit(1)
    }
    if backend == .hid {
        if let error = backend.validationError() {
            print("\(backend.rawValue): \(error)")
            exit(1)
        }
        print("\(backend.rawValue): Began / Changed / Ended / Cancelled OK")
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = SpaceFlowApp()
app.delegate = delegate
app.run()
