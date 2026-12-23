import Cocoa
import ServiceManagement

enum Language: String, CaseIterable {
    case system, zh, en
    var chinese: Bool {
        self == .zh || (self == .system && Locale.preferredLanguages.first?.hasPrefix("zh") == true)
    }
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled"); Monitor.shared.refresh() } }
    @Published var mode: ClickMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    @Published var language: Language { didSet { defaults.set(language.rawValue, forKey: "language") } }
    @Published var showIcon: Bool { didSet { defaults.set(showIcon, forKey: "showIcon") } }
    @Published var showPanel: Bool { didSet { defaults.set(showPanel, forKey: "showPanel") } }
    @Published var excluded: [String:String] { didSet { defaults.set(excluded, forKey: "excluded") } }
    @Published private(set) var login = SMAppService.mainApp.status
    @Published var problem: String?

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["enabled":true, "showIcon":true])
        enabled = d.bool(forKey: "enabled")
        showIcon = d.bool(forKey: "showIcon")
        showPanel = d.bool(forKey: "showPanel")
        mode = ClickMode(rawValue: d.string(forKey: "mode") ?? "") ?? .hide
        language = Language(rawValue: d.string(forKey: "language") ?? "") ?? .system
        excluded = d.dictionary(forKey: "excluded") as? [String:String] ?? [:]
    }

    var policy: ClickPolicy { ClickPolicy(mode: mode, excluded: Set(excluded.keys)) }

    func t(_ zh: String, _ en: String) -> String { language.chinese ? zh : en }
    func syncLogin() { login = SMAppService.mainApp.status }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { problem = error.localizedDescription }
        syncLogin()
    }

    func openAccess() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }

    func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = t("排除", "Exclude")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier else {
                problem = t("无法识别应用", "Could not identify app") + " · " + url.lastPathComponent
                continue
            }
            excluded[id] = url.deletingPathExtension().lastPathComponent
        }
    }
}
