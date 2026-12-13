import AppKit
import SwiftUI

struct BindingEditor: View {
    @State var bindings: [SwipeBinding]
    var capture: (SwipeBinding) -> SwipeBinding?
    var save: ([SwipeBinding]) -> Void
    var close: () -> Void

    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach($bindings) { $binding in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Toggle("有効", isOn: $binding.enabled)
                                Picker("操作", selection: $binding.action) {
                                    ForEach(SwipeAction.allCases, id: \.self) { action in
                                        Text(action.title).tag(action)
                                    }
                                }
                                Button(binding.label) { record(binding) }
                                Spacer()
                                Button("削除", role: .destructive) {
                                    bindings.removeAll { $0.id == binding.id }
                                }
                            }
                            if !binding.sidedKeys.isEmpty {
                                Button("左右どちらの修飾キーでも使う") {
                                    binding.sidedKeys = []
                                }
                            }
                            if binding.action == .wheel || binding.action == .drag {
                                HStack {
                                    Toggle("方向を反転", isOn: $binding.reversed)
                                    Slider(value: $binding.sensitivity, in: 0.25...3, step: 0.05) { Text("感度") }
                                    Text(String(format: "%.2f×", binding.sensitivity))
                                        .monospacedDigit()
                                }
                            } else {
                                HStack {
                                    Slider(value: $binding.animationDuration, in: 0.12...0.8, step: 0.02) {
                                        Text("アニメーション時間")
                                    }
                                    Text(String(format: "%.2f秒", binding.animationDuration))
                                        .monospacedDigit()
                                }
                            }
                            Divider()
                        }
                    }
                }
                .padding(3)
            }
            if let message {
                Text(message).foregroundStyle(.red)
            }
            HStack {
                Button("追加") {
                    bindings.append(SwipeBinding(enabled: false, modifiers: 0))
                    message = nil
                }
                Button("初期値に戻す") {
                    bindings = SwipeBinding.defaults
                    message = nil
                }
                Spacer()
                Button("キャンセル", action: close)
                Button("保存", action: validateAndSave).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 650, minHeight: 420)
    }

    private func record(_ binding: SwipeBinding) {
        guard let updated = capture(binding),
              let index = bindings.firstIndex(where: { $0.id == binding.id }) else { return }
        guard !bindings.contains(where: { updated.conflicts(with: $0) }) else {
            message = "同じ組み合わせが別の操作に登録されています。"
            return
        }
        bindings[index] = updated
        message = nil
    }

    private func validateAndSave() {
        for binding in bindings where binding.enabled {
            guard binding.modifiers != 0 || binding.ordinaryKey != nil else {
                message = "有効な操作にはキーとマウスボタンを登録してください。"
                return
            }
            guard !bindings.contains(where: { binding.conflicts(with: $0) }) else {
                message = "同じ組み合わせが別の操作に登録されています。"
                return
            }
        }
        save(bindings)
    }
}

enum BindingRecorder {
    static func capture(_ binding: SwipeBinding) -> SwipeBinding? {
        let alert = NSAlert()
        alert.messageText = "キーとボタンを登録"
        alert.informativeText = "登録するキーを押したまま、このダイアログの中で使いたいマウスボタンを押してください。Escで中止できます。"
        alert.addButton(withTitle: "キャンセル")
        let window = alert.window
        var ordinaryKey: UInt16?
        var keyName: String?
        var captured: SwipeBinding?
        let events: NSEvent.EventTypeMask = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let monitor = NSEvent.addLocalMonitorForEvents(matching: events) { event in
            guard event.window == window else { return event }
            switch event.type {
            case .keyDown:
                if event.keyCode == 53 {
                    NSApp.abortModal()
                } else {
                    ordinaryKey = event.keyCode
                    keyName = event.charactersIgnoringModifiers.map { name in
                        name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
                            ? name.uppercased() : "キー \(event.keyCode)"
                    }
                }
                return nil
            case .keyUp:
                if ordinaryKey == event.keyCode { ordinaryKey = nil; keyName = nil }
                return nil
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                    .intersection(SwipeBinding.modifierMask)
                guard !flags.isEmpty || ordinaryKey != nil else { return event }
                var updated = binding
                if binding.modifiers == 0 && binding.ordinaryKey == nil { updated.enabled = true }
                updated.button = UInt32(event.buttonNumber)
                updated.modifiers = flags.rawValue
                updated.ordinaryKey = ordinaryKey
                updated.ordinaryKeyName = keyName
                updated.sidedKeys = Set(SwipeBinding.sidedModifiers.filter { flags.contains($0.flag) }
                    .flatMap { [$0.left, $0.right] }
                    .filter { CGEventSource.keyState(.hidSystemState, key: $0) })
                captured = updated
                NSApp.stopModal()
                return nil
            default:
                return event
            }
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        alert.runModal()
        window.orderOut(nil)
        return captured
    }
}
