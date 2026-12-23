import Foundation
import CoreGraphics

enum ClickMode: String, CaseIterable {
    case hide, minimize, single
}

struct ClickPolicy {
    let mode: ClickMode
    let excluded: Set<String>

    static func accepts(flags: CGEventFlags, clickCount: Int64) -> Bool {
        let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]
        return clickCount == 1 && flags.intersection(modifiers).isEmpty
    }

    func matches(id: String, frontURL: URL?, itemURL: URL?) -> Bool {
        guard !id.isEmpty, !excluded.contains(id),
              let frontURL, let itemURL, frontURL.isFileURL, itemURL.isFileURL else { return false }
        return frontURL.standardizedFileURL.path == itemURL.standardizedFileURL.path
    }

    // The return value decides whether Dock should receive the click.
    func consume(windowCount: () -> Int?, stillFrontmost: () -> Bool,
                 requestHide: () -> Void, minimize: () -> Bool) -> Bool {
        if mode == .single && windowCount() != 1 { return false }
        guard stillFrontmost() else { return false }
        guard mode == .hide else { return minimize() }

        // On macOS 26 hide() can return false before didHide is delivered.
        // Once we request the hide, forwarding the same click can reopen the app.
        requestHide()
        return true
    }
}

// Dock can still react to an orphaned mouse-up after the app has hidden.
// Pair by the system mouse event number, even if focus or modifiers changed.
struct DockClickPair {
    private var consumedDown: Int64?

    static let mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
                    | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)

    mutating func reset() { consumedDown = nil }

    mutating func handle(type: CGEventType, number: Int64, flags: CGEventFlags,
                         count: Int64, perform: () -> Bool) -> Bool {
        let previous = consumedDown
        reset()
        if type == .leftMouseUp { return previous == number }
        guard type == .leftMouseDown, ClickPolicy.accepts(flags: flags, clickCount: count),
              perform() else { return false }
        consumedDown = number
        return true
    }
}

enum MonitorState {
    case paused, needsAccess, waitingDock, failed, active

    static func desired(enabled: Bool, trusted: Bool, dock: Bool) -> MonitorState {
        guard enabled else { return .paused }
        guard trusted else { return .needsAccess }
        return dock ? .active : .waitingDock
    }

    func interval(settingsVisible: Bool) -> TimeInterval? {
        switch self {
        case .paused: return nil
        case .active: return settingsVisible ? 5 : 120
        case .needsAccess: return settingsVisible ? 2 : 60
        case .waitingDock, .failed: return settingsVisible ? 5 : 30
        }
    }
}
