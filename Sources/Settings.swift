import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var monitor = Monitor.shared
    @State private var exclusions = false

    private func t(_ zh: String, _ en: String) -> String { prefs.t(zh, en) }
    private var status: String {
        switch monitor.state {
        case .active: t("正在监听程序坞", "Listening for Dock clicks")
        case .needsAccess: t("需要辅助功能权限", "Accessibility access required")
        case .waitingDock: t("正在等待程序坞启动", "Waiting for the Dock")
        case .failed: t("无法连接程序坞，请重试", "Could not connect to the Dock")
        case .paused: t("已暂停，点击由系统处理", "Paused · macOS handles clicks")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 5) {
                    Text("DockMinimizer Local").font(.title2.weight(.semibold))
                    HStack(spacing: 6) {
                        Circle().fill(monitor.state == .active ? Color.green :
                                        (monitor.state == .paused ? .secondary : .orange)).frame(width: 8, height: 8)
                        Text(status).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle(t("启用", "Enable"), isOn: $prefs.enabled).toggleStyle(.switch).labelsHidden()
            }.padding(.horizontal, 20).padding(.vertical, 15)

            if monitor.state == .needsAccess || monitor.state == .failed {
                VStack(alignment: .leading, spacing: 8) {
                    Text(t("在“隐私与安全性 → 辅助功能”中添加并开启本应用。仅监听发给程序坞的左键点击，不记录操作。若授权后仍未连接，请退出并重新打开。",
                           "Allow this app in Privacy & Security → Accessibility. Only left clicks sent to the Dock are monitored. No activity is logged. Reopen the app if needed."))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(t("打开辅助功能设置", "Open Accessibility")) { prefs.openAccess() }
                        Button(t("重新检查", "Check again")) { monitor.refresh() }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 20).padding(.bottom, 14)
            }
            Picker("", selection: $exclusions) {
                Text(t("常规", "General")).tag(false)
                Text(t("排除应用", "Excluded apps") + " (\(prefs.excluded.count))").tag(true)
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 10)
            Divider()
            Group {
                if exclusions { excludedApps } else { general }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Label(t("离线运行 · 无操作日志", "Offline · No activity log"), systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(t("退出应用", "Quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
                Button(t("完成", "Done")) { NSApp.keyWindow?.close() }.keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(minWidth: 460, minHeight: 570)
        .alert(t("未能完成操作", "Could not complete action"), isPresented: Binding(
            get: { prefs.problem != nil }, set: { if !$0 { prefs.problem = nil } }
        )) { Button(t("好", "OK")) { prefs.problem = nil } } message: { Text(prefs.problem ?? "") }
    }

    private var general: some View {
        Form {
            Section {
                Picker(t("点击行为", "Action"), selection: $prefs.mode) {
                    Text(t("隐藏整个应用", "Hide the entire app")).tag(ClickMode.hide)
                    Text(t("最小化当前窗口", "Minimize the focused window")).tag(ClickMode.minimize)
                    Text(t("仅在只有一个窗口时最小化", "Minimize only if there is a single window")).tag(ClickMode.single)
                }.pickerStyle(.radioGroup).labelsHidden()
            } header: {
                Text(t("再次点击前台应用的程序坞图标时", "When clicking the frontmost app’s Dock icon"))
            } footer: {
                Text(prefs.mode == .hide
                     ? t("再次点击图标，交由系统恢复应用。", "Click the icon again to let macOS restore the app.")
                     : t("窗口恢复由系统处理。无法最小化时保留原有点击行为。", "macOS handles restoration and clicks on unsupported windows."))
            }
            Section(t("偏好设置", "Preferences")) {
                Toggle(t("登录时启动", "Open at login"), isOn: Binding(
                    get: { prefs.login == .enabled || prefs.login == .requiresApproval },
                    set: { prefs.setLogin($0) }))
                if prefs.login == .requiresApproval {
                    Button(t("前往系统设置批准登录项", "Approve login item in Settings")) {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
                Toggle(t("启动时显示设置", "Show settings at launch"), isOn: $prefs.showPanel)
                Toggle(t("显示菜单栏图标", "Show menu bar icon"), isOn: $prefs.showIcon)
                if !prefs.showIcon {
                    Text(t("从访达再次打开应用即可返回设置。", "Reopen the app in Finder to return to settings."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker(t("语言", "Language"), selection: $prefs.language) {
                    Text(t("跟随系统", "System")).tag(Language.system)
                    Text("简体中文").tag(Language.zh)
                    Text("English").tag(Language.en)
                }
            }.toggleStyle(.switch)
        }.formStyle(.grouped)
    }

    private var excludedApps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("点击这些应用的图标时，保留程序坞原有行为。", "Keep the normal Dock behavior for these apps."))
                .foregroundStyle(.secondary)
            if prefs.excluded.isEmpty {
                ContentUnavailableView(t("没有排除的应用", "No excluded apps"),
                    systemImage: "square.stack.3d.up",
                    description: Text(t("可一次选择多个应用。", "You can select multiple apps at once.")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(prefs.excluded.keys.sorted(), id: \.self) { id in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(prefs.excluded[id] ?? id).fontWeight(.medium)
                            Text(id).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(t("移除", "Remove")) { prefs.excluded.removeValue(forKey: id) }
                            .buttonStyle(.borderless)
                    }.padding(.vertical, 5)
                }.listStyle(.inset)
            }
            Button { prefs.addApps() } label: { Label(t("添加应用…", "Add apps…"), systemImage: "plus") }
        }.padding(20)
    }
}
