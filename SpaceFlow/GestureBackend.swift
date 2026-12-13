import CoreGraphics
import Foundation

enum GestureBackend: String {
    case legacy = "Dock Swipe (CGEvent)"
    case hid = "Dock Swipe (IOHIDEvent)"

    static var current: Self? {
        switch ProcessInfo.processInfo.operatingSystemVersion.majorVersion {
        case 14...26: .legacy
        case 27: .hid
        default: nil
        }
    }

    func validationError() -> String? {
        SFValidateDockEvents(self == .hid)
    }

    func post(_ frame: DragGesture.Frame, origin: CGPoint) -> Bool {
        let phase: SFDockPhase = switch frame.phase {
        case .began: .began
        case .changed: .changed
        case .ended: .ended
        case .cancelled: .cancelled
        }
        // Dragging right pulls the desktop at the left edge into view.
        let sign = self == .hid ? 1.0 : -1.0
        return SFPostDockEvent(self == .hid, phase, sign * frame.progress, sign * frame.velocity, origin)
    }
}
