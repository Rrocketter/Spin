// PACKAGE: app-shell. Keeps the desktop picture in step with the scene so the
// lock screen shows a still of it (spec §9.7). macOS shows the desktop picture
// there and allows no live content. Main thread only.
import AppKit
import Combine

final class LockScreenCoordinator {
    private let env = AppEnvironment.shared
    private let workspace = NSWorkspace.shared
    private let directory: URL
    private let originals: OriginalWallpaperStore
    private var cancellables = Set<AnyCancellable>()
    private var pending: DispatchWorkItem?
    private var lastKey: LockScreenPlan.Key?
    private var lastRender: Date?
    private var rendering = false
    private var latestFile: URL?
    private var wasEnabled = false

    init(directory: URL = LockScreenFiles.defaultDirectory) {
        self.directory = directory
        originals = OriginalWallpaperStore(folder: directory)
    }

    func start() {
        // Crash recovery: the toggle is off but one of our stills is still the wallpaper.
        if !env.settings.lockScreenEnabled { restoreOriginals() }
        env.changes
            .sink { [weak self] in self?.handleChange() }
            .store(in: &cancellables)
        workspace.notificationCenter
            .publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in self?.spaceChanged() }
            .store(in: &cancellables)
        handleChange()
    }

    /// Puts the user's own pictures back (toggle off, quit, crash recovery).
    /// Only screens that still show one of our stills are touched.
    func restoreOriginals() {
        pending?.cancel()
        let current = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            workspace.desktopImageURL(for: screen).map { (Self.key(for: screen), $0) }
        })
        for key in originals.screensToRestore(current: current) {
            guard let screen = NSScreen.screens.first(where: { Self.key(for: $0) == key }),
                let record = originals.original(for: key)
            else { continue }
            do {
                try workspace.setDesktopImageURL(record.url, for: screen, options: Self.options(record))
            } catch {
                NSLog("Spin: could not restore the wallpaper: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Triggers

    private func handleChange() {
        guard env.settings.lockScreenEnabled else {
            if wasEnabled { restoreOriginals() }
            wasEnabled = false
            lastKey = nil
            return
        }
        wasEnabled = true
        guard let request = currentRequest(), request.key != lastKey else { return }
        lastKey = request.key
        schedule()
    }

    private func schedule() {
        pending?.cancel()
        let delay = LockScreenPlan.delay(now: Date(), lastRender: lastRender)
        let work = DispatchWorkItem { [weak self] in self?.fire() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func spaceChanged() {
        if env.settings.lockScreenEnabled {
            if let latestFile { apply(latestFile) }
        } else {
            restoreOriginals()
        }
    }

    // MARK: Render

    private struct Request {
        var key: LockScreenPlan.Key
        var kind: SceneKind
        var input: SceneInput
        var card: LockScreenRenderer.Card
    }

    /// The picture to render now, or nil while the cover is still loading.
    private func currentRequest() -> Request? {
        let settings = env.settings, store = env.store
        guard LockScreenPlan.artworkSettled(snapshot: store.snapshot, artwork: store.artwork) else { return nil }
        let kind = settings.scene
        let framing = kind.supportsFraming ? settings.framing : .mid
        let input = SceneInput.make(
            snapshot: store.snapshot, artwork: store.artwork, recents: store.recents,
            framing: framing, transparent: false, hideArtWhenPaused: settings.hideArtWhenPaused)
        let key = LockScreenPlan.Key(
            scene: kind, framing: framing, trackID: store.snapshot.track?.id, artworkID: input.artwork?.id)
        return Request(key: key, kind: kind, input: input, card: .init(track: store.snapshot.track))
    }

    private func fire() {
        guard env.settings.lockScreenEnabled, let screen = NSScreen.screens.first ?? NSScreen.main else { return }
        guard !rendering else { return schedule() }
        guard let request = currentRequest() else { return }
        lastKey = request.key
        lastRender = Date()
        rendering = true
        let scale = screen.backingScaleFactor
        let size = CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
        LockScreenRenderer.renderStill(
            kind: request.kind, input: request.input, card: request.card,
            pixelSize: size, scale: scale, directory: directory
        ) { [weak self] url in
            guard let self else { return }
            self.rendering = false
            guard let url, self.env.settings.lockScreenEnabled else { return }
            self.latestFile = url
            self.apply(url)
        }
    }

    // MARK: Wallpaper

    /// Sets `url` on every screen that does not show it yet, saving the user's picture first.
    private func apply(_ url: URL) {
        for screen in NSScreen.screens {
            let current = workspace.desktopImageURL(for: screen)
            if current?.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() { continue }
            let key = Self.key(for: screen)
            let currentOptions = workspace.desktopImageOptions(for: screen)
            if let current {
                originals.recordIfForeign(Self.record(url: current, options: currentOptions), screen: key)
            }
            do {
                try workspace.setDesktopImageURL(
                    url, for: screen,
                    options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])
            } catch {
                NSLog("Spin: could not set the lock screen picture: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Conversions

    /// Stable across launches, unlike the display id.
    static func key(for screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return "main" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func record(url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any]?) -> WallpaperRecord {
        var fill: [Double]?
        if let color = (options?[.fillColor] as? NSColor)?.usingColorSpace(.sRGB) {
            fill = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map(Double.init)
        }
        return WallpaperRecord(
            url: url, scaling: (options?[.imageScaling] as? NSNumber)?.intValue ?? Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue),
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
