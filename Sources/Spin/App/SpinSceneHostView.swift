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
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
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
        scenes[kind]?.viewportDidChange(aspect: bounds.width / bounds.height)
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
            windowVisible = false
            updateRenderingState()
            return
        }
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
        let visible: Bool
        if let window {
            visible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        } else {
            visible = false
        }
        guard visible != windowVisible else { return }
        windowVisible = visible
        updateRenderingState()
        if visible { applyCurrentInput() }
    }

    // MARK: Update loop

    private var policyPaused: Bool { env.isRenderingPaused }

    private func handleChange() {
        let kind = env.settings.effectiveScene
        let sceneChanged = kind != presentedKind
        let previousInput = lastInput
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
            transitioning: transitionDepth > 0, lowPower: env.power.isLowPower)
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
