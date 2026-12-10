// PACKAGE: app-shell. Shows the live overlay while the screen is locked, picks its
// frame rate from the power state, and keeps holes clear for other apps' lock screen
// windows (spec §9.7). Also puts back a
// wallpaper that an older version replaced with a still. Main thread only.
import AppKit
import Combine
import IOKit.ps

@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSManagedDisplayGetCurrentSpace")
private func CGSManagedDisplayGetCurrentSpace(_ connection: Int32, _ display: CFString) -> Int

final class LockScreenCoordinator {
    private let env = AppEnvironment.shared
    private let workspace = NSWorkspace.shared
    private let directory: URL
    private let originals: OriginalWallpaperStore
    private let overlay = LockScreenOverlay()
    private var cancellables = Set<AnyCancellable>()
    private var locked = false
    private var power = LockScreenCoordinator.readPower()
    private var powerSource: CFRunLoopSource?
    private var pollTimer: Timer?
    private var activity: NSObjectProtocol?
    private var scanTimer: Timer?
    private var lockedAt = Date()
    private var lastHoles: [CGRect]?

    static let pollInterval: TimeInterval = 30

    init(directory: URL = LockScreenFiles.defaultDirectory) {
        self.directory = directory
        originals = OriginalWallpaperStore(folder: directory)
    }

    func start() {
        restoreLegacyWallpaper()
        let center = DistributedNotificationCenter.default()
        center.publisher(for: Notification.Name("com.apple.screenIsLocked"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.screenLocked() }
            .store(in: &cancellables)
        center.publisher(for: Notification.Name("com.apple.screenIsUnlocked"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.screenUnlocked() }
            .store(in: &cancellables)
        // The desktop picture can only be read for the Space on screen, so restore again on each Space.
        workspace.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.originals.screenKeys.isEmpty else { return }
                self.restoreLegacyWallpaper()
            }
            .store(in: &cancellables)
        env.changes
            .sink { [weak self] in self?.evaluate() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                if let screen = Self.targetScreen { self?.overlay.reposition(on: screen) }
            }
            .store(in: &cancellables)
    }

    // MARK: Lock and unlock

    private func screenLocked() {
        guard !locked else { return }
        locked = true
        power = Self.readPower()
        startPowerWatch()
        lockedAt = Date()
        lastHoles = nil
        overlay.setOtherHoles([])
        // The store keeps polling Spotify and nothing here pauses it. Keep App Nap away while locked.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Spin lock screen overlay")
        evaluate()
        scanWindows()
    }

    private func screenUnlocked() {
        guard locked else { return }
        locked = false
        stopPowerWatch()
        stopScanning()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        overlay.hide()
    }

    /// Shows the overlay or hides it for the current setting, and sets its frame rate for the power state.
    private func evaluate() {
        guard locked else { return }
        guard env.settings.lockScreenEnabled, let screen = Self.targetScreen else {
            overlay.hide()
            return
        }
        let fps = LockScreenPolicy.framesPerSecond(
            power: LockScreenPower(onACPower: power.onACPower, lowPowerMode: env.power.isLowPower))
        if overlay.isShown {
            overlay.setFramesPerSecond(fps)
        } else {
            overlay.show(on: screen, framesPerSecond: fps)
        }
    }

    // MARK: Other lock screen windows

    /// Looks for windows of other apps on the lock screen, rebuilds the mask when the
    /// set changed, and schedules the next look. Stops when the screen unlocks.
    private func scanWindows() {
        scanTimer?.invalidate()
        scanTimer = nil
        guard locked else { return }
        if let screen = Self.targetScreen, let frame = Self.cgFrame(of: screen) {
            let rects = LockScreenHoles.rects(
                windows: Self.otherWindows(), ownPID: ProcessInfo.processInfo.processIdentifier,
                shieldingLevel: Int(CGShieldingWindowLevel()), screen: frame)
            if lastHoles == nil || LockScreenHoles.changed(lastHoles ?? [], rects) {
                lastHoles = rects
                overlay.setOtherHoles(rects)
            }
        }
        let delay = LockScreenScan.nextInterval(elapsed: Date().timeIntervalSince(lockedAt))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.scanWindows() }
        RunLoop.main.add(timer, forMode: .common)
        scanTimer = timer
    }

    private func stopScanning() {
        scanTimer?.invalidate()
        scanTimer = nil
    }

    /// On-screen windows with owner, layer, bounds and alpha. This needs no permission.
    private static func otherWindows() -> [ForeignWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap(ForeignWindow.init(info:))
    }

    /// The screen in global display coordinates (top left origin).
    private static func cgFrame(of screen: NSScreen) -> CGRect? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return CGDisplayBounds(number.uint32Value)
    }

    private static var targetScreen: NSScreen? { NSScreen.screens.first ?? NSScreen.main }

    // MARK: Power

    private func startPowerWatch() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let coordinator = Unmanaged<LockScreenCoordinator>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { coordinator.refreshPower() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = source
        }
        // Backup for missed notifications.
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in self?.refreshPower() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPowerWatch() {
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        powerSource = nil
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func refreshPower() {
        guard locked else { return }
        power = Self.readPower()
        evaluate()
    }

    /// Power source. `lowPowerMode` is read live elsewhere.
    static func readPower() -> LockScreenPower {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return LockScreenPower(onACPower: false, lowPowerMode: false)
        }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        return LockScreenPower(onACPower: providing == kIOPSACPowerValue, lowPowerMode: false)
    }

    // MARK: Old wallpaper still

    /// An older version set a still as the desktop picture. When a record of the
    /// user's own picture exists and a screen still shows one of our stills, put the
    /// original back and forget that record. The picture can only be read for the Space
    /// on screen, so this runs again on every Space change while records remain. The
    /// still files are deleted only when no record is left and no screen shows a still.
    func restoreLegacyWallpaper() {
        let current = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            workspace.desktopImageURL(for: screen).map { (Self.key(for: screen), $0) }
        })
        let restorable = Set(originals.screensToRestore(current: current))
        for key in current.keys where originals.original(for: key) != nil {
            // A record on a Space that no longer shows a still of ours is stale: the user changed it.
            guard restorable.contains(key) else { originals.remove(screen: key); continue }
            guard let screen = NSScreen.screens.first(where: { Self.key(for: $0) == key }),
                let record = originals.original(for: key)
            else { continue }
            do {
                try workspace.setDesktopImageURL(record.url, for: screen, options: Self.options(record))
                originals.remove(screen: key)
            } catch {
                NSLog("Spin: could not restore the wallpaper: \(error.localizedDescription)")
            }
        }
        let stillShown = NSScreen.screens.contains { screen in
            workspace.desktopImageURL(for: screen).map(originals.isOurs) ?? false
        }
        guard !stillShown, originals.screenKeys.isEmpty else { return }
        LockScreenFiles.removeStills(in: directory)
    }

    // MARK: Conversions

    /// The screen and the Space it shows now. The desktop picture was set per Space,
    /// so each Space has its own record. The display id is not stable across launches.
    static func key(for screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
            let text = CFUUIDCreateString(nil, uuid) as String?
        else { return "main" }
        let space = CGSManagedDisplayGetCurrentSpace(CGSMainConnectionID(), text as CFString)
        return "\(text)@\(space)"
    }

    static func options(_ record: WallpaperRecord) -> [NSWorkspace.DesktopImageOptionKey: Any] {
        var result: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: record.scaling, .allowClipping: record.allowClipping,
        ]
        if let f = record.fill, f.count == 4 {
            result[.fillColor] = NSColor(srgbRed: f[0], green: f[1], blue: f[2], alpha: f[3])
        }
        return result
    }
}
