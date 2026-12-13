struct MonitorSuspension {
    enum Reason: Hashable {
        case systemSleep
        case displaysAsleep
        case inactiveSession
        case screenLocked
        case displayConfiguration
    }

    private var reasons: Set<Reason> = []

    var isSuspended: Bool { !reasons.isEmpty }

    mutating func update(_ reason: Reason, suspended: Bool) {
        if suspended { reasons.insert(reason) }
        else { reasons.remove(reason) }
    }

    func permitsMonitoring(enabled: Bool, recordingBinding: Bool, consoleReady: Bool) -> Bool {
        enabled && !recordingBinding && consoleReady && !isSuspended
    }
}
