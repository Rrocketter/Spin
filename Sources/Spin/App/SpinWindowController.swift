// PACKAGE: app-shell. Owns the one window and rebuilds it when the mode
// (transparent, pinToDesktop) changes. The scene host view is reused (spec §9.1).
import AppKit
import Combine

/// Borderless windows never become key or main, so using the controls does not
/// take focus from the app the user is working in.
private final class SpinPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Keep the frame exactly as set (no clamping below the menu bar).
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class SpinNormalWindow: NSWindow {}

final class SpinWindowController: NSObject, NSWindowDelegate {
    private enum Key {
        static let normalFrame = "window.normalFrame"
        static let floatingCenterX = "window.floating.centerX"
        static let floatingCenterY = "window.floating.centerY"
    }

    private let env = AppEnvironment.shared
    private let defaults = UserDefaults.standard
    let host = SpinSceneHostView(frame: NSRect(x: 0, y: 0, width: 960, height: 600))
    private(set) var window: NSWindow?
    private var configuration: SpinWindowConfiguration?
    private var displaySize: DisplaySize?
    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private var isRebuilding = false

    /// When set, wallpaper mode uses `.desktopWindow + 1` and the pinned
    /// transparent window uses the normal level (spec §9.6 fallback).
    static let useDesktopWindowFallback =
        ProcessInfo.processInfo.environment["SPIN_WINDOW_LEVEL_FALLBACK"] == "1"

    // MARK: Start

    func start() {
        guard !started else { return }
        started = true
        host.start()
        reconfigure()
        env.settingsChanges
            .sink { [weak self] in self?.reconfigure() }
            .store(in: &cancellables)
        NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.screenParametersChanged() }
            .store(in: &cancellables)
    }

    /// Menu: Show Window.
    func showWindow() {
        guard let window else { return }
        window.orderFrontRegardless()
        if configuration?.style == .normal {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        host.windowVisibilityChanged()
        host.refreshHover()
    }

    // MARK: Reconfiguration

    private func reconfigure() {
        let settings = env.settings
        let wanted = SpinWindowConfiguration.make(transparent: settings.transparent, pinToDesktop: settings.pinToDesktop)
        if wanted.needsNewWindow(comparedTo: configuration) || window == nil {
            rebuild(for: wanted)
        } else if wanted.style == .floating, displaySize != settings.displaySize {
            displaySize = settings.displaySize
            if let window {
                window.setFrame(SpinWindowGeometry.resized(window.frame, to: settings.displaySize.windowSize), display: true)
                persistPosition()
            }
        }
    }

    private func rebuild(for wanted: SpinWindowConfiguration) {
        isRebuilding = true
        defer { isRebuilding = false }
        let old = window
        let wasVisible = old?.isVisible ?? false
        let first = old == nil
        configuration = wanted
        displaySize = env.settings.displaySize

        let new = makeWindow(for: wanted)
        old?.delegate = nil
        old?.contentView = NSView()
        old?.orderOut(nil)
        window = new
        new.contentView = host
        host.configure(transparent: wanted.isTransparent)
        env.interaction.acceptsMouse = wanted.acceptsMouse
        if !wanted.acceptsMouse { env.interaction.isHovering = false }
        applyGeometry(to: new, configuration: wanted)

        switch wanted.style {
        case .normal:
            new.makeKeyAndOrderFront(nil)
            if first || !wasVisible { NSApp.activate(ignoringOtherApps: true) }
        case .wallpaper, .floating:
            new.orderFrontRegardless()
        }
        old?.close()
        host.windowVisibilityChanged()
        host.needsLayout = true
        host.refreshHover()
        DispatchQueue.main.async { [weak self] in self?.host.refreshHover() }
    }

    private func makeWindow(for c: SpinWindowConfiguration) -> NSWindow {
        let window: NSWindow
        switch c.style {
        case .normal:
            let w = SpinNormalWindow(
                contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            w.title = "Spin"
            w.titlebarAppearsTransparent = true
            w.contentMinSize = NSSize(width: 480, height: 300)
            w.backgroundColor = .black
            window = w
        case .wallpaper, .floating:
            let p = SpinPanel(
                contentRect: NSRect(x: 0, y: 0, width: 570, height: 380),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            p.isFloatingPanel = false
            p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = true
            window = p
        }
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.hasShadow = c.hasShadow
        window.isMovableByWindowBackground = c.isMovableByBackground
        window.ignoresMouseEvents = !c.acceptsMouse
        window.isOpaque = !c.isTransparent
        if c.isTransparent { window.backgroundColor = .clear }
        if c.style == .wallpaper { window.backgroundColor = .black }
        window.level = Self.level(for: c.level)

        var behavior: NSWindow.CollectionBehavior = []
        if c.joinsAllSpaces { behavior.formUnion([.canJoinAllSpaces, .stationary, .ignoresCycle]) }
        if c.style == .wallpaper { behavior.insert(.fullScreenAuxiliary) }
        window.collectionBehavior = behavior
        return window
    }

    static func level(for level: SpinWindowConfiguration.Level) -> NSWindow.Level {
        func key(_ k: CGWindowLevelKey) -> Int { Int(CGWindowLevelForKey(k)) }
        switch level {
        case .normal:
            return .normal
        case .belowDesktopIcons:
            let base = useDesktopWindowFallback ? key(.desktopWindow) + 1 : key(.desktopIconWindow) - 1
            return NSWindow.Level(rawValue: base)
        case .aboveDesktopIcons:
            return useDesktopWindowFallback ? .normal : NSWindow.Level(rawValue: key(.desktopIconWindow) + 1)
        }
    }

    // MARK: Geometry

    private var primaryScreen: NSScreen? { NSScreen.screens.first ?? NSScreen.main }

    private func applyGeometry(to window: NSWindow, configuration c: SpinWindowConfiguration) {
        switch c.style {
        case .normal:
            host.overlayInsets = .zero
            window.setFrame(initialNormalFrame(), display: true)
        case .wallpaper:
            guard let screen = primaryScreen else { return }
            host.overlayInsets = SpinWindowGeometry.overlayInsets(screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
            window.setFrame(screen.frame, display: true)
        case .floating:
            host.overlayInsets = .zero
            window.setFrame(initialFloatingFrame(), display: true)
        }
    }

    private func initialNormalFrame() -> NSRect {
        if let text = defaults.string(forKey: Key.normalFrame) {
            let saved = NSRectFromString(text)
            if saved.width >= 480, saved.height >= 300,
               NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) {
                return saved
            }
        }
        let area = primaryScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: 960, height: 600)
        return NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func initialFloatingFrame() -> NSRect {
        let size = env.settings.displaySize.windowSize
        if defaults.object(forKey: Key.floatingCenterX) != nil, defaults.object(forKey: Key.floatingCenterY) != nil {
            let center = CGPoint(x: defaults.double(forKey: Key.floatingCenterX), y: defaults.double(forKey: Key.floatingCenterY))
            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(center) }) {
                return SpinWindowGeometry.frame(size: size, center: center, within: screen.visibleFrame)
            }
        }
        let area = primaryScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return SpinWindowGeometry.defaultFloatingFrame(size: size, visibleFrame: area)
    }

    private func screenParametersChanged() {
        guard let window, let c = configuration else { return }
        switch c.style {
        case .wallpaper:
            guard let screen = primaryScreen else { return }
            host.overlayInsets = SpinWindowGeometry.overlayInsets(screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
            window.setFrame(screen.frame, display: true)
        case .floating:
            if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) {
                window.setFrame(initialFloatingFrame(), display: true)
            }
        case .normal:
            break
        }
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) { persistPosition() }
    func windowDidEndLiveResize(_ notification: Notification) { persistPosition() }

    private func persistPosition() {
        guard !isRebuilding, let window, let c = configuration else { return }
        switch c.style {
        case .normal:
            defaults.set(NSStringFromRect(window.frame), forKey: Key.normalFrame)
        case .floating:
            defaults.set(Double(window.frame.midX), forKey: Key.floatingCenterX)
            defaults.set(Double(window.frame.midY), forKey: Key.floatingCenterY)
        case .wallpaper:
            break
        }
    }

    func windowWillClose(_ notification: Notification) {
        host.windowVisibilityChanged()
        env.interaction.isHovering = false
    }
}
