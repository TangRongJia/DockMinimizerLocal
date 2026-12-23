import Cocoa

enum DockAction {
    // Keep AX work on the synchronous click path bounded. A slow app keeps the default Dock action.
    private static func limit(_ element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, 0.045)
    }

    private static func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func iconURL(in dock: AXUIElement, point: CGPoint) -> URL? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(dock, Float(point.x), Float(point.y), &hit) == .success,
              let item = hit else { return nil }
        limit(item)
        guard read(item, kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole else { return nil }
        let value = read(item, kAXURLAttribute)
        if let url = value as? URL { return url }
        if let text = value as? String { return URL(string: text) }
        return nil
    }

    private static func minimizeFocused(_ app: AXUIElement) -> Bool {
        guard let value = read(app, kAXFocusedWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return false }
        let window = value as! AXUIElement
        limit(window)
        guard read(window, kAXMinimizedAttribute) as? Bool == false else { return false }
        return AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
    }

    static func handle(point: CGPoint, dock: AXUIElement, policy: ClickPolicy) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isHidden,
              let id = app.bundleIdentifier, !policy.excluded.contains(id) else { return false }
        limit(dock)
        guard policy.matches(id: id, frontURL: app.bundleURL, itemURL: iconURL(in: dock, point: point)) else {
            return false
        }
        let pid = app.processIdentifier
        func appElement() -> AXUIElement {
            let element = AXUIElementCreateApplication(pid)
            limit(element)
            return element
        }
        return policy.consume(windowCount: {
            var count = 0
            let status = AXUIElementGetAttributeValueCount(appElement(), kAXWindowsAttribute as CFString, &count)
            return status == .success ? count : nil
        }, stillFrontmost: {
            !app.isTerminated && !app.isHidden && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }, requestHide: { _ = app.hide() }, minimize: { minimizeFocused(appElement()) })
    }
}
