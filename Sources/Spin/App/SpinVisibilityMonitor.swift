// PACKAGE: app-shell. Tells the scene host when nobody can see the scene:
// the desktop is covered by other windows, or the display is asleep, the
// session is inactive, the screen is locked or the screen saver runs.
// Main thread only. Fails open: any doubt means `.live`.
import AppKit
import CoreGraphics

final class SpinVisibilityMonitor {
    private(set) var presence: SpinPresence = .live
    var onChange: ((SpinPresence) -> Void)?

    private weak var window: NSWindow?
    private var pollTimer: Timer?
    private var screenSaverTimer: Timer?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var coveredPolls = 0
    private var covered = false
    private var displayAsleep = false
    private var sessionInactive = false
    private var locked = false
    private var screenSaver = false

    func start(window: NSWindow) {
        stop()
        self.window = window
        observe(window)
        evaluate()
        schedulePoll()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        screenSaverTimer?.invalidate()
        screenSaverTimer = nil
        for entry in observers { entry.center.removeObserver(entry.token) }
        observers.removeAll()
        coveredPolls = 0
        covered = false
        displayAsleep = false
        sessionInactive = false
        locked = false
        screenSaver = false
        window = nil
        publish(.live)
    }

    deinit { stop() }

    // MARK: Observation

    private func observe(_ window: NSWindow) {
        let workspace = NSWorkspace.shared.notificationCenter
        let checkNow: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in checkNow {
            add(workspace, name) { [weak self] _ in self?.poll() }
        }
        add(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in self?.poll() }
        add(NotificationCenter.default, NSWindow.didChangeOcclusionStateNotification, object: window) { [weak self] _ in self?.poll() }

        add(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] _ in self?.set(\.displayAsleep, true) }
        add(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] _ in self?.wake() }
        add(workspace, NSWorkspace.sessionDidResignActiveNotification) { [weak self] _ in self?.set(\.sessionInactive, true) }
        add(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] _ in self?.wake() }

        let distributed = DistributedNotificationCenter.default()
        add(distributed, Notification.Name("com.apple.screenIsLocked")) { [weak self] _ in self?.set(\.locked, true) }
        add(distributed, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] _ in self?.wake() }
        add(distributed, Notification.Name("com.apple.screensaver.didstart")) { [weak self] _ in self?.screenSaverStarted() }
        add(distributed, Notification.Name("com.apple.screensaver.didstop")) { [weak self] _ in self?.set(\.screenSaver, false) }
    }

    private func add(
        _ center: NotificationCenter, _ name: Notification.Name, object: AnyObject? = nil,
        _ handler: @escaping (Notification) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main, using: handler)
        observers.append((center, token))
    }

    private func set(_ key: ReferenceWritableKeyPath<SpinVisibilityMonitor, Bool>, _ value: Bool) {
        self[keyPath: key] = value
        if !screenSaver { screenSaverTimer?.invalidate(); screenSaverTimer = nil }
        evaluate()
    }

    /// Wake, unlock and session-active clear every away reason.
    private func wake() {
        displayAsleep = false
        sessionInactive = false
        locked = false
        screenSaver = false
        screenSaverTimer?.invalidate()
        screenSaverTimer = nil
        poll()
    }

    // MARK: Screen saver

    private func screenSaverStarted() {
        screenSaver = true
        evaluate()
        screenSaverTimer?.invalidate()
        // A missed "didstop" must not leave the wallpaper frozen: check that the saver still shows.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.screenSaver else { return }
            if !Self.screenSaverWindowExists() { self.set(\.screenSaver, false) }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        screenSaverTimer = timer
    }

    private static func screenSaverWindowExists() -> Bool {
        let level = Int(CGWindowLevelForKey(.screenSaverWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowLayer as String] as? Int) == level }
    }

    // MARK: Coverage

    private func schedulePoll() {
        pollTimer?.invalidate()
        // Away: no coverage work. A slow tick only re-checks the away flags.
        let interval: TimeInterval = isAway ? 10 : (covered ? 1 : 2)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.poll() }
        timer.tolerance = isAway ? 2 : (covered ? 0.2 : 0.5)
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func poll() {
        defer { schedulePoll() }
        if isAway { healMissedWake() }
        guard isAway == false, let window else { return }
        guard window.isVisible, let area = Self.cgArea(of: window) else {
            apply(covered: false)
            return
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenAboveWindow, .excludeDesktopElements], CGWindowID(window.windowNumber)) as? [[String: Any]] ?? []
        let windows = list.compactMap(Self.coverWindow(from:))
        apply(covered: SpinCoverage.isCovered(area: area, windows: windows, ownPID: ownPID))
    }

    /// A missed wake, unlock or resume event must not leave the scene frozen: re-read the real state.
    private func healMissedWake() {
        var changed = false
        if displayAsleep, CGDisplayIsAsleep(CGMainDisplayID()) == 0 { displayAsleep = false; changed = true }
        if sessionInactive || locked,
           let info = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if sessionInactive, (info["kCGSSessionOnConsoleKey"] as? Bool) == true { sessionInactive = false; changed = true }
            if locked, (info["CGSSessionScreenIsLocked"] as? Bool) != true { locked = false; changed = true }
        }
        if changed { evaluate() }
    }

    private func apply(covered isCovered: Bool) {
        let next = SpinCoverage.nextCoveredState(current: covered, coveredPolls: coveredPolls, covered: isCovered)
        covered = next.state
        coveredPolls = next.coveredPolls
        evaluate()
    }

    private var isAway: Bool { displayAsleep || sessionInactive || locked || screenSaver }

    private func evaluate() {
        publish(isAway ? .away : (covered ? .covered : .live))
    }

    private func publish(_ value: SpinPresence) {
        guard value != presence else { return }
        presence = value
        onChange?(value)
    }

    private static func coverWindow(from info: [String: Any]) -> SpinCoverWindow? {
        guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return nil }
        let pid = Int32((info[kCGWindowOwnerPID as String] as? NSNumber)?.intValue ?? 0)
        return SpinCoverWindow(
            bounds: bounds,
            layer: info[kCGWindowLayer as String] as? Int ?? 0,
            alpha: (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
            ownerPID: pid,
            ownerIsRegularApp: NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular)
    }

    /// The window frame clipped to its screen's visible frame, in global display
    /// coordinates (top left origin).
    private static func cgArea(of window: NSWindow) -> CGRect? {
        guard let screen = window.screen ?? NSScreen.main, let primary = NSScreen.screens.first else { return nil }
        // A window on more than one display is only partly measured here: fail open (live).
        let touching = NSScreen.screens.filter { $0.frame.intersects(window.frame) && !$0.frame.intersection(window.frame).isEmpty }
        if touching.count > 1 { return nil }
        let clipped = window.frame.intersection(screen.visibleFrame)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
        return CGRect(
            x: clipped.minX, y: primary.frame.height - clipped.maxY,
            width: clipped.width, height: clipped.height)
    }
}
