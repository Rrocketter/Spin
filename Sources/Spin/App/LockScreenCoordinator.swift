// PACKAGE: app-shell. Shows the live overlay while the screen is locked, picks its
// frame rate from the power state, and keeps the desktop picture a still of the same
// scene so the overlay's holes blend in (spec §9.7). Puts the user's own picture back
// when the feature is off, on quit and after a crash. Main thread only.
import AppKit
import Combine
import IOKit.ps
import os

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
    private var lastWindows: [ForeignWindow] = []
    private var lockLogged = false
    private var lockedWorkActive = false
    private let log = Logger(subsystem: "com.local.spin", category: "lockscreen")

    // The still behind the holes.
    private var stillKey: LockScreenStillKey?
    private var latestStill: URL?
    private var pendingStill: DispatchWorkItem?
    private var rendering = false
    private var wasEnabled = false
    private var failures = 0
    private var renderGaveUp = false
    private var restoreAttempts = 0
    /// True when our still is the wallpaper of the screen, so the wide soft hole blends.
    private var blended = false {
        didSet { overlay.setBlended(blended) }
    }

    static let pollInterval: TimeInterval = 30

    init(directory: URL = LockScreenFiles.defaultDirectory) {
        self.directory = directory
        originals = OriginalWallpaperStore(folder: directory)
    }

    func start() {
        // Crash recovery: the toggle is off but one of our stills may still be the wallpaper.
        if !env.settings.lockScreenEnabled { restoreOriginals() }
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
            .sink { [weak self] _ in self?.spaceChanged() }
            .store(in: &cancellables)
        env.settingsChanges
            .sink { [weak self] in
                self?.evaluate()
                self?.syncStill()
            }
            .store(in: &cancellables)
        // The still follows the cover, the recents and the play status (Hide Artwork When Paused
        // puts the status into the key). A progress tick or a track-time change changes none of them.
        Publishers.Merge3(
            env.store.$artwork.map { $0?.id }.removeDuplicates().map { _ in () },
            env.store.$recents.map { $0.map(\.id) }.removeDuplicates().map { _ in () },
            env.store.$snapshot.map(\.status).removeDuplicates().map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.syncStill() }
        .store(in: &cancellables)
        // Signals that often come before a lock: render a pending still at once.
        let flushNames: [(NotificationCenter, Notification.Name)] = [
            (center, Notification.Name("com.apple.screensaver.didstart")),
            (center, Notification.Name("com.apple.screenIsLocked")),
            (workspace.notificationCenter, NSWorkspace.sessionDidResignActiveNotification),
            (workspace.notificationCenter, NSWorkspace.screensDidSleepNotification),
            (workspace.notificationCenter, NSWorkspace.willSleepNotification),
        ]
        for (source, name) in flushNames {
            source.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.flushPendingStill() }
                .store(in: &cancellables)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                if let screen = Self.targetScreen { self?.overlay.reposition(on: screen) }
                self?.syncStill()
            }
            .store(in: &cancellables)
        syncStill()
    }

    /// Quit: put the user's picture back on the Space on screen.
    func stop() {
        pendingStill?.cancel()
        restoreOriginals()
    }

    // MARK: Lock and unlock

    private func screenLocked() {
        guard !locked else { return }
        locked = true
        // A manual lock: render a still that is waiting for its debounce now.
        flushPendingStill()
        // A render that gave up is tried again on the next lock.
        if renderGaveUp, env.settings.lockScreenEnabled {
            renderGaveUp = false
            failures = 0
            scheduleStill()
        }
        guard env.settings.lockScreenEnabled else { return }
        startLockedWork()
        evaluate()
    }

    /// Power watch, App Nap guard and window scan. Runs only while locked with the feature on.
    private func startLockedWork() {
        guard locked, !lockedWorkActive else { return }
        lockedWorkActive = true
        env.presence.setLockOverlayLive(true)
        power = Self.readPower()
        startPowerWatch()
        lockedAt = Date()
        lastHoles = nil
        lastWindows = []
        lockLogged = false
        overlay.setOtherHoles([])
        // The store keeps polling Spotify and nothing here pauses it. Keep App Nap away while locked.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Spin lock screen overlay")
        scanWindows()
    }

    private func stopLockedWork() {
        guard lockedWorkActive else { return }
        lockedWorkActive = false
        env.presence.setLockOverlayLive(false)
        stopPowerWatch()
        stopScanning()
        if !lockLogged { logLock() }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func screenUnlocked() {
        guard locked else { return }
        locked = false
        stopLockedWork()
        overlay.hide()
    }

    /// Shows the overlay or hides it for the current setting, and sets its frame rate for the power state.
    private func evaluate() {
        guard locked else { return }
        guard env.settings.lockScreenEnabled, let screen = Self.targetScreen else {
            stopLockedWork()
            overlay.hide()
            return
        }
        startLockedWork()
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
            let windows = Self.otherWindows()
            lastWindows = windows
            var rects = LockScreenHoles.rects(
                windows: windows, ownPID: ProcessInfo.processInfo.processIdentifier,
                shieldingLevel: Int(CGShieldingWindowLevel()), screen: frame)
            // Other apps' panels stay covered unless the hidden knob asks for holes.
            if !LockScreenDebug.foreignHolesEnabled() { rects = [] }
            if lastHoles == nil || LockScreenHoles.changed(lastHoles ?? [], rects) {
                lastHoles = rects
                overlay.setOtherHoles(rects)
            }
        }
        let elapsed = Date().timeIntervalSince(lockedAt)
        if !lockLogged, elapsed >= LockScreenScan.fastDuration { logLock() }
        // The windows only matter for the log unless the hidden knob asks for holes.
        if lockLogged, !LockScreenDebug.foreignHolesEnabled() { return }
        let delay = LockScreenScan.nextInterval(elapsed: elapsed)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.scanWindows() }
        RunLoop.main.add(timer, forMode: .common)
        scanTimer = timer
    }

    /// Writes the windows seen and the holes chosen, once per lock.
    private func logLock() {
        lockLogged = true
        let own = ProcessInfo.processInfo.processIdentifier
        let seen = lastWindows.filter { $0.ownerPID != own && $0.layer > 0 }
        let text = seen.prefix(40).map(\.logDescription).joined(separator: "; ")
        let holes = (lastHoles ?? []).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }
            .joined(separator: "; ")
        let levels = "spaceLevel=\(LockScreenDebug.spaceLevel()) windowLevel=\(LockScreenDebug.windowLevel()) foreignHoles=\(LockScreenDebug.foreignHolesEnabled())"
        log.notice("lock: \(levels, privacy: .public) windows(\(seen.count, privacy: .public))=[\(text, privacy: .public)] holes=[\(holes, privacy: .public)]")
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

    // MARK: Wallpaper still

    /// Keeps the still current: restores the user's picture when the feature goes off,
    /// and renders a new still when scene, framing or size changed.
    private func syncStill() {
        guard env.settings.lockScreenEnabled else {
            pendingStill?.cancel()
            if wasEnabled { restoreOriginals() }
            wasEnabled = false
            stillKey = nil
            renderGaveUp = false
            failures = 0
            return
        }
        wasEnabled = true
        guard let key = currentStillKey(), key != stillKey else { return }
        stillKey = key
        failures = 0
        renderGaveUp = false
        scheduleStill()
    }

    private func currentStillKey() -> LockScreenStillKey? {
        guard let screen = Self.targetScreen else { return nil }
        let input = LockScreenSceneBuilder.input(settings: env.settings, store: env.store)
        return LockScreenSceneBuilder.stillKey(settings: env.settings, input: input, pixelSize: Self.pixelSize(of: screen))
    }

    private static func pixelSize(of screen: NSScreen) -> CGSize {
        CGSize(width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)
    }

    private func scheduleStill() {
        pendingStill?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.renderStill() }
        pendingStill = work
        DispatchQueue.main.asyncAfter(deadline: .now() + LockScreenStillPlan.debounce, execute: work)
    }

    /// Runs a waiting render now instead of after the debounce.
    private func flushPendingStill() {
        guard let work = pendingStill, !work.isCancelled else { return }
        work.cancel()
        pendingStill = nil
        renderStill()
    }

    private func renderStill() {
        guard env.settings.lockScreenEnabled, let screen = Self.targetScreen else { return }
        guard !rendering else { return scheduleStill() }
        let size = Self.pixelSize(of: screen)
        let kind = env.settings.scene
        let key = stillKey
        let input = LockScreenSceneBuilder.stillInput(
            from: LockScreenSceneBuilder.input(settings: env.settings, store: env.store))
        rendering = true
        LockScreenStillRenderer.render(kind: kind, input: input, pixelSize: size, directory: directory) { [weak self] url in
            guard let self else { return }
            self.rendering = false
            guard self.env.settings.lockScreenEnabled else { return }
            guard let url else { return self.renderFailed(key: key) }
            self.failures = 0
            self.latestStill = url
            self.applyStill(url)
        }
    }

    /// The still could not be made. Retry the same key a few times, then give up on it.
    /// The key stays set, so nothing tries again until the key changes or the next lock.
    private func renderFailed(key: LockScreenStillKey?) {
        guard key == stillKey else { return scheduleStill() }
        guard failures < LockScreenStillPlan.maxRetries else {
            if !renderGaveUp { log.error("could not render the lock screen still; giving up until the scene changes or the next lock") }
            renderGaveUp = true
            return
        }
        failures += 1
        log.error("could not render the lock screen still (attempt \(self.failures, privacy: .public))")
        DispatchQueue.main.asyncAfter(deadline: .now() + LockScreenStillPlan.retryDelay(afterFailures: failures)) { [weak self] in
            guard let self, self.env.settings.lockScreenEnabled, self.stillKey == key else { return }
            self.scheduleStill()
        }
    }

    private func spaceChanged() {
        if env.settings.lockScreenEnabled {
            if let latestStill { applyStill(latestStill) }
        } else if !originals.screenKeys.isEmpty {
            restoreOriginals()
        }
    }

    /// Sets `url` as the picture of the target screen on the Space on screen, saving the
    /// user's own picture first. A picture that cannot be put back (Aerial, dynamic, a
    /// folder or no file) is never replaced.
    private func applyStill(_ url: URL) {
        guard let screen = Self.targetScreen, let current = workspace.desktopImageURL(for: screen) else { return }
        if current.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() { blended = true; return }
        let key = Self.key(for: screen)
        if originals.isOurs(current) {
            // An older still of ours: only go on when the user's picture is saved.
            guard originals.original(for: key) != nil else { blended = false; return }
        } else if LockScreenWallpaper.isRestorable(current) {
            originals.recordIfForeign(
                Self.record(url: current, options: workspace.desktopImageOptions(for: screen)), screen: key)
        } else {
            // Aerial, dynamic or a folder: the hole would show the user's own picture, so use the tight hole.
            if blended { log.notice("wallpaper cannot be replaced; using the tight password hole") }
            blended = false
            return
        }
        do {
            try workspace.setDesktopImageURL(
                url, for: screen,
                options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])
            blended = true
        } catch {
            blended = false
            NSLog("Spin: could not set the lock screen picture: \(error.localizedDescription)")
        }
    }

    /// Tries the restore again after a delay, a few times, when setting the picture threw.
    private func scheduleRestoreRetry() {
        guard restoreAttempts < LockScreenStillPlan.maxRetries else {
            log.error("giving up on restoring the wallpaper until the next Space change")
            restoreAttempts = 0
            return
        }
        restoreAttempts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + LockScreenStillPlan.retryDelay(afterFailures: restoreAttempts)) { [weak self] in
            guard let self, !self.env.settings.lockScreenEnabled, !self.originals.screenKeys.isEmpty else { return }
            self.restoreOriginals()
        }
    }

    /// Puts the user's own picture back on every screen that shows one of our stills on
    /// the Space on screen, and forgets that record. A record on a Space whose picture is
    /// no longer ours is stale (the user changed it) and is dropped. The picture can only
    /// be read for the Space on screen, so this runs again on every Space change while
    /// records remain. Still files are deleted only when no record is left and no screen
    /// shows one.
    func restoreOriginals() {
        let current = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            workspace.desktopImageURL(for: screen).map { (Self.key(for: screen), $0) }
        })
        let restorable = Set(originals.screensToRestore(current: current))
        var retryRestore = false
        for key in current.keys where originals.original(for: key) != nil {
            guard restorable.contains(key) else { originals.remove(screen: key); continue }
            guard let screen = NSScreen.screens.first(where: { Self.key(for: $0) == key }),
                let record = originals.original(for: key)
            else { continue }
            do {
                try workspace.setDesktopImageURL(record.url, for: screen, options: Self.options(record))
                originals.remove(screen: key)
            } catch {
                if FileManager.default.fileExists(atPath: record.url.path) {
                    log.error("could not restore the wallpaper: \(error.localizedDescription, privacy: .public)")
                    retryRestore = true
                } else {
                    // The user's file is gone: drop the record and keep our still. Stills stay while a screen shows one.
                    log.error("original wallpaper is gone (\(record.url.lastPathComponent, privacy: .public)); keeping the Spin still")
                    originals.remove(screen: key)
                }
            }
        }
        if retryRestore { scheduleRestoreRetry() } else { restoreAttempts = 0 }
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

    static func record(url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any]?) -> WallpaperRecord {
        var fill: [Double]?
        if let color = (options?[.fillColor] as? NSColor)?.usingColorSpace(.sRGB) {
            fill = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map(Double.init)
        }
        return WallpaperRecord(
            url: url,
            scaling: (options?[.imageScaling] as? NSNumber)?.intValue ?? Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue),
            allowClipping: (options?[.allowClipping] as? NSNumber)?.boolValue ?? true, fill: fill)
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
