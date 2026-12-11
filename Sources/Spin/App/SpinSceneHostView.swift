// PACKAGE: app-shell. The scene host (spec §9.6): an SCNView with the SwiftUI
// overlay above it, the scene lifecycle and the update loop.
import AppKit
import Combine
import SceneKit
import SpriteKit
import SwiftUI

/// SCNView that lets a drag on the scene move the window (transparent mode).
private final class SpinSCNView: SCNView {
    var allowsWindowDrag = false

    override var mouseDownCanMoveWindow: Bool { allowsWindowDrag }

    override func mouseDown(with event: NSEvent) {
        if allowsWindowDrag, let window {
            window.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Hosting view for the overlay. Clicks act at once, even when Spin is not active.
private final class SpinOverlayHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { allowsWindowDrag }
    var allowsWindowDrag = false

    required init(rootView: AnyView) { super.init(rootView: rootView) }
    @MainActor @preconcurrency required dynamic init?(coder: NSCoder) { fatalError("not used") }
}

final class SpinSceneHostView: NSView {
    private let env = AppEnvironment.shared
    private let scnView: SpinSCNView
    private let overlay: SpinOverlayHostingView

    private var scenes: [SceneKind: SpinScene] = [:]
    private var presentedKind: SceneKind?
    private var transitionDepth = 0
    private var cancellables = Set<AnyCancellable>()
    private var windowObservers: [NSObjectProtocol] = []
    private var progressTimer: Timer?
    private var trackingArea: NSTrackingArea?
    private var windowVisible = true
    private var occlusionVisible = true
    private var presence: SpinPresence = .live
    private let visibilityMonitor = SpinVisibilityMonitor()
    private var animatingUntil = Date.distantPast
    private var settleTimer: Timer?
    private var lastAspect: CGFloat = 0
    private var lastInput: SceneInput?
    private var lastRenderPaused: Bool?

    /// Space to keep clear around the overlay (wallpaper mode: menu bar and Dock).
    var overlayInsets: SpinWindowGeometry.Insets = .zero {
        didSet { if overlayInsets != oldValue { needsLayout = true } }
    }

    private(set) var isTransparent = false

    override init(frame frameRect: NSRect) {
        scnView = SpinSCNView(frame: frameRect)
        let env = AppEnvironment.shared
        let root = AnyView(
            NowPlayingOverlay()
                .environmentObject(env.store)
                .environmentObject(env.settings)
                .environmentObject(env.power)
                .environmentObject(env.interaction))
        overlay = SpinOverlayHostingView(rootView: root)
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        scnView.antialiasingMode = .multisampling4X
        scnView.autoenablesDefaultLighting = false
        scnView.allowsCameraControl = false
        scnView.autoresizingMask = [.width, .height]
        addSubview(scnView)

        overlay.sceneBridgingOptions = []
        overlay.wantsLayer = true
        overlay.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(overlay)

        applyTransparency(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit {
        progressTimer?.invalidate()
        settleTimer?.invalidate()
        windowObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: Start

    /// Begin the update loop. Call once.
    func start() {
        guard cancellables.isEmpty else { return }
        env.changes
            .sink { [weak self] in self?.handleChange() }
            .store(in: &cancellables)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.progressTick() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
        visibilityMonitor.onChange = { [weak self] value in
            self?.presence = value
            self?.windowVisibilityChanged()
        }
        handleChange()
    }

    // MARK: Mode

    /// Switch the view between opaque and transparent presentation.
    func configure(transparent: Bool) {
        isTransparent = transparent
        applyTransparency(transparent)
        handleChange()
    }

    private func applyTransparency(_ transparent: Bool) {
        scnView.allowsWindowDrag = transparent
        overlay.allowsWindowDrag = transparent
        scnView.backgroundColor = transparent ? .clear : .black
        scnView.layer?.isOpaque = !transparent
        scnView.layer?.backgroundColor = transparent ? NSColor.clear.cgColor : NSColor.black.cgColor
        overlay.layer?.isOpaque = false
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        scnView.frame = bounds
        let i = overlayInsets
        overlay.frame = NSRect(
            x: bounds.minX + i.left, y: bounds.minY + i.bottom,
            width: max(0, bounds.width - i.left - i.right),
            height: max(0, bounds.height - i.top - i.bottom))
        notifyViewport()
    }

    private func notifyViewport() {
        guard bounds.width > 0, bounds.height > 0, let kind = presentedKind else { return }
        let aspect = bounds.width / bounds.height
        if abs(aspect - lastAspect) > 0.0001 {
            lastAspect = aspect
            beginAnimating()
        }
        scenes[kind]?.viewportDidChange(aspect: aspect)
        requestStillRedrawIfNeeded()
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { setHovering(env.interaction.acceptsMouse) }
    override func mouseExited(with event: NSEvent) { setHovering(false) }

    private func setHovering(_ value: Bool) {
        if env.interaction.isHovering != value { env.interaction.isHovering = value }
    }

    /// Re-evaluate hover after the window changed (the pointer may already be inside).
    func refreshHover() {
        guard let window, window.isVisible, env.interaction.acceptsMouse else {
            setHovering(false)
            return
        }
        setHovering(window.frame.contains(NSEvent.mouseLocation))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Window observation

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        guard let window else {
            visibilityMonitor.stop()
            presence = .live
            occlusionVisible = false
            windowVisible = false
            env.presence.setMainLive(false)
            updateRenderingState()
            return
        }
        visibilityMonitor.start(window: window)
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.didChangeScreenNotification,
        ]
        for name in names {
            windowObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.windowVisibilityChanged()
            })
        }
        windowVisibilityChanged()
    }

    /// Call after ordering the window in or out.
    func windowVisibilityChanged() {
        if let window {
            occlusionVisible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        } else {
            occlusionVisible = false
        }
        // Occlusion stays "visible" for a desktop-level window that other apps cover,
        // so the visibility monitor decides the rest (spec §9.6).
        let visible = occlusionVisible && presence == .live
        env.presence.setMainLive(visible)
        guard visible != windowVisible else { return }
        windowVisible = visible
        // Frames resume with the catch-up motion; the settle timer pauses them again.
        if visible { beginAnimating() }
        updateRenderingState()
        if visible { applyCurrentInput() }
    }

    // MARK: Update loop

    private var policyPaused: Bool { env.isRenderingPaused }

    private func handleChange() {
        let kind = env.settings.effectiveScene
        let sceneChanged = kind != presentedKind
        let previousInput = lastInput
        let newInput = env.sceneInput()
        if sceneChanged || previousInput.map({ Self.differsBeyondProgress($0, newInput) }) ?? true {
            // Unpause before the apply so its animation can run (spec §9.6).
            beginAnimating()
            updateRenderingState()
        }
        if sceneChanged {
            present(kind)
        } else {
            applyCurrentInput()
        }
        let wasPaused = lastRenderPaused
        updateRenderingState()
        // A poll that changes nothing must not force a redraw while rendering is paused.
        if sceneChanged || lastInput != previousInput || lastRenderPaused != wasPaused {
            requestStillRedrawIfNeeded()
        }
    }

    private static func differsBeyondProgress(_ a: SceneInput, _ b: SceneInput) -> Bool {
        var a = a, b = b
        a.progress = 0
        b.progress = 0
        return a != b
    }

    /// Keep rendering for `RenderPolicy.settleTime` so an animated change can finish.
    private func beginAnimating() {
        animatingUntil = Date().addingTimeInterval(RenderPolicy.settleTime)
        settleTimer?.invalidate()
        let timer = Timer(timeInterval: RenderPolicy.settleTime + 0.05, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.updateRenderingState()
            self.requestStillRedrawIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        settleTimer = timer
    }

    private func progressTick() {
        let state = currentRenderState()
        guard SpinRenderState.shouldTickProgress(isPlaying: env.store.snapshot.isPlaying, state: state) else { return }
        applyCurrentInput()
    }

    private func scene(for kind: SceneKind) -> SpinScene {
        if let existing = scenes[kind] { return existing }
        let made = SceneRegistry.make(kind)
        scenes[kind] = made
        return made
    }

    private func applyCurrentInput() {
        guard let kind = presentedKind, let scene = scenes[kind] else { return }
        let input = env.sceneInput()
        lastInput = input
        scene.apply(input, animated: SpinRenderState.shouldAnimateApply(policyPaused: policyPaused))
    }

    private func present(_ kind: SceneKind) {
        let spinScene = scene(for: kind)
        let animated = SpinRenderState.shouldAnimateApply(policyPaused: policyPaused)
        let input = env.sceneInput()
        lastInput = input
        spinScene.apply(input, animated: animated && presentedKind != nil)
        if bounds.width > 0, bounds.height > 0 {
            spinScene.viewportDidChange(aspect: bounds.width / bounds.height)
        }
        let first = presentedKind == nil
        presentedKind = kind
        if first {
            scnView.scene = spinScene.scene
            scnView.pointOfView = spinScene.pointOfView
        } else {
            transitionDepth += 1
            updateRenderingState()
            scnView.present(
                spinScene.scene,
                with: SKTransition.crossFade(withDuration: 0.4),
                incomingPointOfView: spinScene.pointOfView
            ) { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.transitionDepth = max(0, self.transitionDepth - 1)
                    // Release scenes that are no longer shown; they rebuild on demand.
                    if self.transitionDepth == 0, let shown = self.presentedKind {
                        self.scenes = self.scenes.filter { $0.key == shown }
                    }
                    self.updateRenderingState()
                    self.requestStillRedrawIfNeeded()
                }
            }
        }
    }

    // MARK: Rendering state

    private func currentRenderState() -> SpinRenderState {
        SpinRenderState.decide(
            policyPaused: policyPaused, windowVisible: windowVisible,
            transitioning: transitionDepth > 0, lowPower: env.power.isLowPower,
            spinning: lastInput?.isSpinning ?? env.sceneInput().isSpinning,
            animating: Date() < animatingUntil,
            wallpaper: env.settings.displayMode == .wallpaper, framing: env.settings.effectiveFraming)
    }

    private func updateRenderingState() {
        let state = currentRenderState()
        lastRenderPaused = state.isPaused
        for spinScene in scenes.values {
            spinScene.scene.isPaused = state.isPaused
        }
        if state.isPaused {
            scnView.isPlaying = false
            scnView.rendersContinuously = false
        } else {
            scnView.preferredFramesPerSecond = state.framesPerSecond
            scnView.isPlaying = true
        }
    }

    /// One redraw after an unanimated apply so the still picture follows the music.
    private func requestStillRedrawIfNeeded() {
        let state = currentRenderState()
        guard SpinRenderState.needsStillRedraw(policyPaused: policyPaused, state: state), windowVisible else { return }
        scnView.needsDisplay = true
        // Textures can take a frame to upload; draw once more shortly after.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.scnView.needsDisplay = true
        }
    }
}
