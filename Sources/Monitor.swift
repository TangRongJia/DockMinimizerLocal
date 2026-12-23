import Cocoa

// The tap is attached exclusively to the main run loop and to the current Dock PID.
private func dockCallback(_ proxy: CGEventTapProxy, _ type: CGEventType,
                          _ event: CGEvent, _ context: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard type == .leftMouseDown || type == .leftMouseUp else {
        MainActor.assumeIsolated { Monitor.shared.interrupted() }
        return .passUnretained(event)
    }
    let number = event.getIntegerValueField(.mouseEventNumber)
    let flags = event.flags
    let count = event.getIntegerValueField(.mouseEventClickState)
    let point = type == .leftMouseDown ? event.location : CGPoint.zero
    let consumed = MainActor.assumeIsolated {
        Monitor.shared.receive(type, number: number, flags: flags, count: count, point: point)
    }
    return consumed ? nil : .passUnretained(event)
}

@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()
    @Published private(set) var state = MonitorState.paused
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var dock: AXUIElement?
    private var dockPID: pid_t?
    private var timer: Timer?
    private var period: TimeInterval?
    private var handling = false
    private var pair = DockClickPair()
    var settingsVisible = false { didSet { refresh() } }

    private init() {}

    private func install(_ pid: pid_t) -> Bool {
        guard let port = CGEvent.tapCreateForPid(pid: pid, place: .tailAppendEventTap,
                    options: .defaultTap, eventsOfInterest: DockClickPair.mask, callback: dockCallback, userInfo: nil)
        else { return false }
        guard let runSource = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        tap = port
        source = runSource
        dockPID = pid
        dock = AXUIElementCreateApplication(pid)
        CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return CGEvent.tapIsEnabled(tap: port)
    }

    private func detach() {
        pair.reset()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        dock = nil
        dockPID = nil
    }

    func stop() {
        detach()
        timer?.invalidate()
        timer = nil
        period = nil
    }

    func refresh() {
        let enabled = Preferences.shared.enabled
        let trusted = enabled && AXIsProcessTrusted()
        let pid = trusted ? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .first(where: { !$0.isTerminated })?.processIdentifier : nil
        var next = MonitorState.desired(enabled: enabled, trusted: trusted, dock: pid != nil)
        if let pid {
            let healthy = tap.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false
            if pid != dockPID || !healthy {
                detach()
                if !install(pid) { detach(); next = .failed }
            }
        } else { detach() }
        if state != next { state = next }
        let interval = next.interval(settingsVisible: settingsVisible)
        guard period != interval else { return }
        timer?.invalidate()
        timer = nil
        period = interval
        if let interval {
            let check = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
                MainActor.assumeIsolated { Monitor.shared.refresh() }
            }
            check.tolerance = interval * 0.2
            timer = check
        }
    }

    fileprivate func interrupted() {
        pair.reset()
        DispatchQueue.main.async { Monitor.shared.refresh() }
    }

    fileprivate func receive(_ type: CGEventType, number: Int64, flags: CGEventFlags,
                             count: Int64, point: CGPoint) -> Bool {
        guard !handling, let dock, state == .active, Preferences.shared.enabled else { return false }
        handling = true
        defer { handling = false }
        // Do not hold an exclusive reference to a stored property across AX calls.
        let currentTap = tap
        var sequence = pair
        let consumed = sequence.handle(type: type, number: number, flags: flags, count: count) {
            guard AXIsProcessTrusted() else {
                DispatchQueue.main.async { Monitor.shared.refresh() }
                return false
            }
            return DockAction.handle(point: point, dock: dock, policy: Preferences.shared.policy)
        }
        if tap === currentTap { pair = sequence }
        return consumed
    }
}
