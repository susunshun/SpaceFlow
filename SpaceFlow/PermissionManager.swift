import ApplicationServices

struct PermissionStatus: Equatable {
    let accessibility: Bool
    let inputMonitoring: Bool
    let eventPosting: Bool

    var isReady: Bool { accessibility && inputMonitoring && eventPosting }

    var rows: [(String, Bool)] {
        [("アクセシビリティ", accessibility), ("入力監視", inputMonitoring), ("イベント送信", eventPosting)]
    }
}

enum PermissionManager {
    static func status() -> PermissionStatus {
        PermissionStatus(accessibility: AXIsProcessTrusted(), inputMonitoring: CGPreflightListenEventAccess(),
                         eventPosting: CGPreflightPostEventAccess())
    }

    static func request() {
        let current = status()
        if !current.accessibility {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        } else if !current.eventPosting {
            _ = CGRequestPostEventAccess()
        }
        if !current.inputMonitoring { _ = CGRequestListenEventAccess() }
    }
}
