import XCTest

final class MonitorSuspensionTests: XCTestCase {
    func testDisplayWakeDoesNotOverrideScreenLock() {
        var state = MonitorSuspension()
        state.update(.screenLocked, suspended: true)
        state.update(.displaysAsleep, suspended: true)

        state.update(.displaysAsleep, suspended: false)
        XCTAssertFalse(state.permitsMonitoring(enabled: true, recordingBinding: false, consoleReady: true))

        state.update(.screenLocked, suspended: false)
        XCTAssertTrue(state.permitsMonitoring(enabled: true, recordingBinding: false, consoleReady: true))
    }

    func testWakeWaitsForAnActiveConsoleAndRespectsManualDisable() {
        var state = MonitorSuspension()
        state.update(.systemSleep, suspended: true)
        state.update(.inactiveSession, suspended: true)

        state.update(.systemSleep, suspended: false)
        XCTAssertTrue(state.isSuspended)
        state.update(.inactiveSession, suspended: false)

        XCTAssertFalse(state.permitsMonitoring(enabled: true, recordingBinding: false, consoleReady: false))
        XCTAssertFalse(state.permitsMonitoring(enabled: false, recordingBinding: false, consoleReady: true))
        XCTAssertFalse(state.permitsMonitoring(enabled: true, recordingBinding: true, consoleReady: true))
        XCTAssertTrue(state.permitsMonitoring(enabled: true, recordingBinding: false, consoleReady: true))
    }

    func testDisplayReconfigurationDoesNotClearAnotherSuspension() {
        var state = MonitorSuspension()
        state.update(.systemSleep, suspended: true)
        state.update(.displayConfiguration, suspended: true)
        state.update(.displayConfiguration, suspended: true)
        state.update(.displayConfiguration, suspended: false)

        XCTAssertTrue(state.isSuspended)
        state.update(.systemSleep, suspended: false)
        XCTAssertFalse(state.isSuspended)
    }
}
