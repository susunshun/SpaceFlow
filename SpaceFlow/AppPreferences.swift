import Foundation

enum FrameCadence: Int, CaseIterable, Codable {
    case display
    case fixed60
    case fixed120

    var title: String {
        switch self {
        case .display: "ディスプレイ同期"
        case .fixed60: "60 Hz固定"
        case .fixed120: "120 Hz固定"
        }
    }

    var timerRate: Double { self == .fixed60 ? 60 : 120 }
}

struct MotionTuning: Codable, Equatable {
    var dragSensitivity = 1.0
    var wheelSensitivity = 1.0
    var dragDeadZone = 4.0
    var commitDistance = 0.42
}

struct AppPreferences: Codable, Equatable {
    var enabled = false
    var showMenuBarIcon = true
    var cadence: FrameCadence = .fixed120
    var motion = MotionTuning()
    var debugLogging = false
}
