import Cocoa
import SwiftUI
import Combine

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let prefs = Preferences.shared
    private let monitor = Monitor.shared
    private var item: NSStatusItem?
    private var window: NSWindow?
    private var iconObservation: AnyCancellable?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        iconObservation = prefs.$showIcon.sink { [weak self] visible in self?.showIcon(visible) }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        monitor.refresh()
        let first = !UserDefaults.standard.bool(forKey: "hasLaunched")
        if first || prefs.showPanel || (prefs.enabled && monitor.state != .active) { openSettings() }
        UserDefaults.standard.set(true, forKey: "hasLaunched")
    }

    @objc private func workspaceChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == "com.apple.dock" else { return }
        monitor.refresh()
    }

    @objc private func wake() { monitor.refresh() }

    func applicationDidBecomeActive(_ notification: Notification) {
        prefs.syncLogin()
        monitor.refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        monitor.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    private func showIcon(_ visible: Bool) {
        if let item { NSStatusBar.system.removeStatusItem(item); self.item = nil }
        guard visible else { return }
        let button = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "DockMinimizer Local")
            ?? NSImage(systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "DockMinimizer Local")
        if let image { image.isTemplate = true; button.button?.image = image }
        else { button.button?.title = "⌄" }
        button.button?.toolTip = "DockMinimizer Local"
        let menu = NSMenu()
        menu.delegate = self
        button.menu = menu
        item = button
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let t = prefs.t
        func add(_ name: String, _ action: Selector, shortcut: String = "") {
            let entry = menu.addItem(withTitle: name, action: action, keyEquivalent: shortcut)
            entry.target = self
        }
        add(t("设置…", "Settings…"), #selector(openSettings), shortcut: ",")
        add(prefs.enabled ? t("暂停监听", "Pause") : t("恢复监听", "Resume"), #selector(toggle))
        menu.addItem(.separator())
        add(t("退出 DockMinimizer Local", "Quit DockMinimizer Local"), #selector(quit), shortcut: "q")
    }

    @objc private func toggle() {
        prefs.enabled.toggle()
        if prefs.enabled && monitor.state != .active { openSettings() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openSettings() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 490, height: 640),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.title = "DockMinimizer Local"
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            let host = NSHostingView(rootView: SettingsView())
            host.sizingOptions = [.minSize]
            panel.contentView = host
            panel.center()
            window = panel
        }
        monitor.settingsVisible = true
        NSApp.activate(ignoringOtherApps: true)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidMiniaturize(_ notification: Notification) { monitor.settingsVisible = false }
    func windowDidDeminiaturize(_ notification: Notification) { monitor.settingsVisible = true }
    func windowWillClose(_ notification: Notification) { monitor.settingsVisible = false }
}
