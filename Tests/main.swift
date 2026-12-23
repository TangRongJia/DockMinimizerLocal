import Foundation
import CoreGraphics

var passed = 0
@MainActor func check(_ condition: Bool, _ name: String) {
    guard condition else { fatalError("Failed: " + name) }
    passed += 1
}

let hide = ClickPolicy(mode: .hide, excluded: ["blocked"])
let url = URL(fileURLWithPath: "/Applications/A.app", isDirectory: true)
func matches(_ path: String) -> Bool {
    hide.matches(id: "A", frontURL: url, itemURL: URL(fileURLWithPath: path, isDirectory: true))
}
check(matches("/Applications/A.app"), "same app")
check(!matches("/Applications/A Beta.app"), "partial names")
check(!matches("/other/A.app"), "duplicate names")
check(!hide.matches(id: "blocked", frontURL: url, itemURL: url), "excluded")
check(!hide.matches(id: "", frontURL: url, itemURL: url), "missing identity")
check(!hide.matches(id: "A", frontURL: url, itemURL: nil), "missing AXURL")
check(!hide.matches(id: "A", frontURL: nil, itemURL: url), "missing foreground URL")
check(!hide.matches(id: "A", frontURL: url, itemURL: URL(string:"https://example.org/Applications/A.app")), "non-file URL")
check(ClickPolicy.accepts(flags: [], clickCount: 1), "plain click")
check(ClickPolicy.accepts(flags: .maskAlphaShift, clickCount: 1), "caps lock")
check(!ClickPolicy.accepts(flags: [], clickCount: 2), "second click")
for flag: CGEventFlags in [.maskCommand,.maskControl,.maskAlternate,.maskShift,.maskSecondaryFn] {
    check(!ClickPolicy.accepts(flags: flag, clickCount: 1), "modified click")
}

for mode in ClickMode.allCases {
    for count: Int? in [nil,0,1,2,5] {
        for foreground in [true,false] {
            for success in [true,false] {
                var called = [ClickMode]()
                var queries = 0
                let consumed = ClickPolicy(mode: mode, excluded: []).consume(
                    windowCount: { queries += 1; return count }, stillFrontmost: { foreground },
                    requestHide: { called.append(.hide) },
                    minimize: { called.append(.minimize); return success })
                let act = foreground && (mode != .single || count == 1)
                check(queries == (mode == .single ? 1 : 0), "lazy count")
                check(called == (act ? [mode == .hide ? .hide : .minimize] : []), "action selection")
                check(consumed == (act && (mode == .hide || success)), "consume a hide request or successful minimize")
            }
        }
    }
}
for enabled in [true,false] {
    for trusted in [true,false] {
        for dock in [true,false] {
            let state = MonitorState.desired(enabled: enabled, trusted: trusted, dock: dock)
            if !enabled { check(state == .paused, "pause overrides authorization") }
            else if !trusted { check(state == .needsAccess, "permission revoked") }
            else if !dock { check(state == .waitingDock, "Dock restart") }
            else { check(state == .active, "ready") }
        }
    }
}
check(MonitorState.paused.interval(settingsVisible: true) == nil, "pause stops timer")
check(MonitorState.active.interval(settingsVisible: false) == 120, "background interval")
check(MonitorState.needsAccess.interval(settingsVisible: true) == 2, "quick permission feedback")
// Regression: Dock must not receive a release that reopens the app we just hid.
check(DockClickPair.mask == (1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.leftMouseUp.rawValue),
      "both edges, left button only")
var pair = DockClickPair()
var actions = 0
@MainActor func down(_ n: Int64, _ ok: Bool, flags: CGEventFlags = [], count: Int64 = 1) -> Bool {
    pair.handle(type: .leftMouseDown, number: n, flags: flags, count: count) {
        actions += 1
        return ok
    }
}
@MainActor func up(_ n: Int64, flags: CGEventFlags = []) -> Bool {
    pair.handle(type: .leftMouseUp, number: n, flags: flags, count: 0) {
        fatalError("mouse-up must not act on the new foreground app")
    }
}
check(!up(1), "unpaired release")
check(down(2, true) && up(2), "hide consumes both edges")
check(!up(2), "a duplicate release is not consumed")
check(!down(3, false) && !up(3), "subsequent restore goes to Dock")
check(down(4, true) && up(4, flags: .maskShift), "modifier pressed during click")
check(down(5, true) && !up(6), "unrelated release passes")
check(down(7, true) && !down(8, false) && !up(8) && !up(7), "lost up does not eat a later click")
check(down(9, true), "pending release before suspend")
pair.reset()
check(!up(9), "clear pending edge on detach, pause or tap interruption")
let before = actions
check(!down(10, true, flags: .maskCommand) && !up(10), "both edges for modified click pass")
check(!down(11, true, count: 2) && !up(11), "second click passes")
check(actions == before, "no callback for modified or repeated click")
check(down(0, true) && up(0) && !down(0, false) && !up(0), "zero and reused event numbers")

// Real sequence observed with Calculator: hide returns false, then didHide
// arrives, then the mouse is released. No second action should run on release.
var hideRequests = 0
@MainActor func delayedHide() -> Bool {
    hideRequests += 1
    return false
}
func unexpectedWindowQuery() -> Int? { fatalError("hide must not count windows") }
func unexpectedMinimize() -> Bool { fatalError("hide must not minimize") }
let swallowed = pair.handle(type: .leftMouseDown, number: 201, flags: [], count: 1) {
    hide.consume(windowCount: unexpectedWindowQuery, stillFrontmost: { true },
                 requestHide: { _ = delayedHide() }, minimize: unexpectedMinimize)
}
check(swallowed && hideRequests == 1, "false synchronous hide result cannot forward the down")
check(up(201), "release is consumed after asynchronous hide")
let forwardedRestore = pair.handle(type: .leftMouseDown, number: 202, flags: [], count: 1) {
    hide.consume(windowCount: unexpectedWindowQuery, stillFrontmost: { false },
                 requestHide: { _ = delayedHide() }, minimize: unexpectedMinimize)
}
check(!forwardedRestore && !up(202) && hideRequests == 1, "next click restores through Dock")
print("Passed \(passed) checks")
