import AppKit
import ServiceManagement
import SwiftUI

final class SettingsModel: ObservableObject {
    @Published var preferences = SettingsStore.loadPreferences()
    @Published var bindings = SettingsStore.loadBindings()
    @Published var bindingRevision = 0
    @Published var permissions = PermissionManager.status()
    @Published var compatibility = ""
    @Published var runtime = "停止中"
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    let update: (AppPreferences) -> Void
    let captureBinding: (SwipeBinding) -> SwipeBinding?
    let saveBindings: ([SwipeBinding]) -> Void
    let requestPermissions: () -> Void
    let quit: () -> Void

    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var confirmReset = false

    var body: some View {
        TabView {
            general.tabItem { Label("一般", systemImage: "gearshape") }
            BindingEditor(bindings: model.bindings, capture: captureBinding, save: saveBindings, close: {
                model.bindingRevision += 1
            })
            .id(model.bindingRevision)
            .tabItem { Label("操作", systemImage: "cursorarrow") }
            advanced.tabItem { Label("詳細", systemImage: "slider.horizontal.3") }
        }
        .padding(14)
        .frame(minWidth: 690, minHeight: 490)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatus()
        }
    }

    private var general: some View {
        Form {
            Section("アプリケーション") {
                Toggle("SpaceFlowを有効にする", isOn: setting(\.enabled))
                LabeledContent("入力監視", value: model.runtime)
                Toggle("メニューバーに表示", isOn: setting(\.showMenuBarIcon))
                if !model.preferences.showMenuBarIcon {
                    Text("FinderでSpaceFlowを開き直すと設定を表示できます。")
                        .foregroundStyle(.secondary)
                }
                Toggle("ログイン時に起動", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: setLoginItem
                ))
                if loginStatus == .requiresApproval {
                    Button("システム設定でログイン項目を許可") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }

            Section("権限と互換性") {
                ForEach(model.permissions.rows, id: \.0) { row in
                    LabeledContent(row.0, value: row.1 ? "許可済み" : "未許可")
                }
                LabeledContent("macOS", value: model.compatibility)
                HStack {
                    Button("権限を要求", action: requestPermissions)
                    Button("状態を更新", action: refreshStatus)
                }
            }

            Section {
                Button("設定を初期化…", role: .destructive) { confirmReset = true }
                Button("SpaceFlowを終了", action: quit)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("割り当てとアプリの設定を初期値に戻しますか？", isPresented: $confirmReset) {
            Button("初期化", role: .destructive) {
                saveBindings(SwipeBinding.defaults)
                update(AppPreferences())
            }
        }
    }

    private var advanced: some View {
        Form {
            Section("操作感") {
                Slider(value: setting(\.motion.dragSensitivity), in: 0.5...2, step: 0.05) {
                    Text("ドラッグ感度（\(model.preferences.motion.dragSensitivity, specifier: "%.2f")×）")
                }
                Slider(value: setting(\.motion.wheelSensitivity), in: 0.5...2, step: 0.05) {
                    Text("ホイール感度（\(model.preferences.motion.wheelSensitivity, specifier: "%.2f")×）")
                }
                Slider(value: setting(\.motion.dragDeadZone), in: 0...20, step: 1) {
                    Text("ドラッグのデッドゾーン（\(model.preferences.motion.dragDeadZone, specifier: "%.0f") pt）")
                } minimumValueLabel: {
                    Text("0")
                } maximumValueLabel: {
                    Text("20 pt")
                }
                Slider(value: setting(\.motion.commitDistance), in: 0.20...0.8, step: 0.01) {
                    Text("ドラッグの確定距離（\(model.preferences.motion.commitDistance * 100, specifier: "%.0f")%）")
                }
                Text("短いドラッグでも、十分な速度があれば切り替わります。ボタン操作の時間は「操作」で設定します。")
                    .foregroundStyle(.secondary)
            }
            Section("送信") {
                Picker("送信頻度", selection: setting(\.cadence)) {
                    ForEach(FrameCadence.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Toggle("デバッグログ", isOn: setting(\.debugLogging))
            }
        }
        .formStyle(.grouped)
    }

    private func setting<Value>(_ path: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { model.preferences[keyPath: path] },
            set: { value in
                var updated = model.preferences
                updated[keyPath: path] = value
                update(updated)
            }
        )
    }

    private func setLoginItem(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = error.localizedDescription
        }
        refreshStatus()
    }

    private func refreshStatus() {
        model.permissions = PermissionManager.status()
        loginStatus = SMAppService.mainApp.status
    }
}
