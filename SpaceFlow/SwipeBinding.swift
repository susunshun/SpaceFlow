import CoreGraphics
import Foundation

enum SwipeAction: String, CaseIterable, Codable {
    case drag, wheel, left, right

    var title: String {
        switch self {
        case .drag: "ドラッグ"
        case .wheel: "ホイール"
        case .left: "ボタンで左へ"
        case .right: "ボタンで右へ"
        }
    }
}

struct SwipeBinding: Identifiable, Equatable, Codable {
    static let modifierMask: CGEventFlags = [.maskAlternate, .maskCommand, .maskControl, .maskShift, .maskSecondaryFn]

    // Virtual key codes come from the active keyboard layout's physical keys.
    static let sidedModifiers: [(flag: CGEventFlags, name: String, left: UInt16, right: UInt16)] = [
        (.maskCommand, "Command", 55, 54), (.maskAlternate, "Option", 58, 61),
        (.maskControl, "Control", 59, 62), (.maskShift, "Shift", 56, 60)
    ]

    var id = UUID()
    var action: SwipeAction = .drag
    var enabled = true
    var button: UInt32 = 2
    var modifiers: UInt64 = CGEventFlags.maskAlternate.rawValue
    var sidedKeys: Set<UInt16> = []
    var ordinaryKey: UInt16?
    var ordinaryKeyName: String?
    var reversed = false
    var sensitivity = 1.0
    var animationDuration = 0.28

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }

    var label: String {
        var parts: [String] = []
        for group in Self.sidedModifiers where flags.contains(group.flag) {
            let sides = sidedKeys.intersection([group.left, group.right])
            if sides.isEmpty { parts.append(group.name) }
            if sides.contains(group.left) { parts.append("左\(group.name)") }
            if sides.contains(group.right) { parts.append("右\(group.name)") }
        }
        if flags.contains(.maskSecondaryFn) { parts.append("Fn") }
        if let ordinaryKey { parts.append(ordinaryKeyName ?? "キー \(ordinaryKey)") }
        let buttonName: String = switch button {
            case 0: "左ボタン"
            case 1: "右ボタン"
            case 2: "中ボタン"
            default: "ボタン \(UInt64(button) + 1)"
        }
        parts.append(buttonName)
        return parts.joined(separator: "＋")
    }

    static var defaults: [Self] {
        [
            .init(action: .drag, button: 2),
            .init(action: .drag, button: 0, modifiers: CGEventFlags([.maskAlternate, .maskShift]).rawValue),
            .init(action: .wheel, button: 2, modifiers: CGEventFlags([.maskAlternate, .maskControl]).rawValue),
            .init(action: .left, button: 3),
            .init(action: .right, button: 4)
        ]
    }

    func matchesSides(isKeyDown: (UInt16) -> Bool) -> Bool {
        Self.sidedModifiers.allSatisfy { group in
            let pair = [group.left, group.right]
            let required = sidedKeys.intersection(pair)
            return required.isEmpty || required == Set(pair.filter(isKeyDown))
        }
    }

    func conflicts(with other: Self) -> Bool {
        guard id != other.id, enabled, other.enabled, button == other.button,
              modifiers == other.modifiers, ordinaryKey == other.ordinaryKey else { return false }
        return Self.sidedModifiers.allSatisfy { group in
            let pair = [group.left, group.right]
            let first = sidedKeys.intersection(pair)
            let second = other.sidedKeys.intersection(pair)
            return first.isEmpty || second.isEmpty || first == second
        }
    }
}

struct BindingResolver {
    var bindings: [SwipeBinding]

    func resolve(button: CGMouseButton, flags: CGEventFlags, isKeyDown: (UInt16) -> Bool) -> SwipeBinding? {
        let mask = flags.intersection(SwipeBinding.modifierMask).rawValue
        let candidates = bindings.filter {
            $0.enabled && $0.button == button.rawValue && $0.modifiers == mask && $0.matchesSides(isKeyDown: isKeyDown)
        }
        let pressed = Set(candidates.compactMap(\.ordinaryKey)).filter(isKeyDown)
        guard pressed.count <= 1 else { return nil }
        let matches = candidates.filter { $0.ordinaryKey == pressed.first }
        return matches.count == 1 ? matches.first : nil
    }
}

enum SettingsStore {
    private static let bindingsKey = "swipeBindings"
    private static let preferencesKey = "appPreferences"

    static func loadPreferences(from defaults: UserDefaults = .standard) -> AppPreferences {
        guard let data = defaults.data(forKey: preferencesKey),
              let value = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return value
    }

    static func savePreferences(_ preferences: AppPreferences, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: preferencesKey)
        }
    }

    static func loadBindings() -> [SwipeBinding] {
        guard let data = UserDefaults.standard.data(forKey: bindingsKey),
              let bindings = try? JSONDecoder().decode([SwipeBinding].self, from: data) else {
            return SwipeBinding.defaults
        }
        return bindings
    }

    static func saveBindings(_ bindings: [SwipeBinding]) {
        if let data = try? JSONEncoder().encode(bindings) {
            UserDefaults.standard.set(data, forKey: bindingsKey)
        }
    }
}
