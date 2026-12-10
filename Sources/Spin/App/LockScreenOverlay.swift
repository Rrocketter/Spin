// PACKAGE: app-shell. The live lock screen overlay (spec §9.7): a window that is
// never key, never main and ignores the mouse, a content view with two layouts,
// and the SwiftUI text block. Main thread only.
import AppKit
import Combine
import SceneKit
import SwiftUI

/// Never takes keyboard focus or mouse, so the macOS password field keeps working.
final class LockScreenPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Title, artist and a live progress bar.
struct LockScreenInfoView: View {
    @ObservedObject var store: NowPlayingStore
    var boxed: Bool

    var body: some View {
        let track = store.snapshot.track
        let artist = OverlayLogic.artist(for: track)
        VStack(alignment: .leading, spacing: 3) {
            Text(OverlayLogic.title(for: track))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if !artist.isEmpty {
                Text(artist)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            if OverlayLogic.showsProgress(store.snapshot) {
                OverlayProgressBar(snapshot: store.snapshot).padding(.top, 6)
            }
        }
        .shadow(color: .black.opacity(0.55), radius: 6, y: 1)
        .padding(boxed ? 18 : 0)
        .background {
            if boxed { RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.45)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: boxed ? .bottomLeading : .center)
    }
}

/// Holds the SCNView and the two layouts. `attach` builds everything, `detach`
/// releases the scene and the SwiftUI views, so nothing renders while unlocked.
final class LockScreenContentView: NSView {
    private let env = AppEnvironment.shared
    private var scnView: SCNView?
    private var info: NSHostingView<LockScreenInfoView>?
    private var spinScene: SpinScene?
    private var presentedKind: SceneKind?
    private var cancellables = Set<AnyCancellable>()
    private var progressTimer: Timer?
    private(set) var currentLayout: LockScreenLayout?
    private var maskSize: CGSize = .zero

    private let cardBox = NSView()
    private let blur = NSVisualEffectView()
    private let shade = NSView()
    private let shadeGradient = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        cardBox.wantsLayer = true
        cardBox.layer?.cornerRadius = 28
        cardBox.layer?.cornerCurve = .continuous
        cardBox.layer?.masksToBounds = true
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        cardBox.addSubview(blur)

        shade.wantsLayer = true
        shadeGradient.colors = [NSColor.black.withAlphaComponent(0.55).cgColor, NSColor.clear.cgColor]
        shadeGradient.startPoint = CGPoint(x: 0.5, y: 1)
        shadeGradient.endPoint = CGPoint(x: 0.5, y: 0)
        shade.layer?.addSublayer(shadeGradient)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { progressTimer?.invalidate() }

    var isAttached: Bool { scnView != nil }

    // MARK: Attach and detach

    /// Starts rendering in `layout`. Safe to call again to change the layout.
    func attach(layout newLayout: LockScreenLayout) {
        if currentLayout == newLayout, scnView != nil { return }
        currentLayout = newLayout
        if scnView == nil {
            let view = SCNView(frame: bounds)
            view.autoenablesDefaultLighting = false
            view.allowsCameraControl = false
            view.antialiasingMode = .multisampling4X
            scnView = view
            env.changes
                .sink { [weak self] in self?.handleChange() }
                .store(in: &cancellables)
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.applyInput() }
            RunLoop.main.add(timer, forMode: .common)
            progressTimer = timer
        }
        rebuildViews()
        handleChange()
    }

    /// Stops rendering and releases the scene, the SCNView and the text views.
    func detach() {
        cancellables.removeAll()
        progressTimer?.invalidate()
        progressTimer = nil
        if let scnView {
            scnView.isPlaying = false
            scnView.rendersContinuously = false
            scnView.scene = nil
            scnView.removeFromSuperview()
        }
        scnView = nil
        info?.removeFromSuperview()
        info = nil
        spinScene = nil
        presentedKind = nil
        currentLayout = nil
        cardBox.removeFromSuperview()
        shade.removeFromSuperview()
        layer?.mask = nil
        maskSize = .zero
    }

    private func rebuildViews() {
        guard let scnView, let layout = currentLayout else { return }
        [cardBox, shade].forEach { $0.removeFromSuperview() }
        scnView.removeFromSuperview()
        info?.removeFromSuperview()
        let host = NSHostingView(rootView: LockScreenInfoView(store: env.store, boxed: layout == .full))
        host.sceneBridgingOptions = []
        info = host
        switch layout {
        case .card:
            layer?.mask = nil
            maskSize = .zero
            scnView.backgroundColor = .clear
            scnView.layer?.isOpaque = false
            addSubview(cardBox)
            cardBox.addSubview(scnView)
            cardBox.addSubview(host)
        case .full:
            scnView.backgroundColor = .black
            scnView.layer?.isOpaque = true
            addSubview(scnView)
            addSubview(shade)
            addSubview(host)
        }
        needsLayout = true
        // The scene kind or the input differs between layouts.
        spinScene = nil
        presentedKind = nil
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        guard let layout = currentLayout, let scnView else { return }
        switch layout {
        case .card:
            cardBox.frame = LockScreenGeometry.cardFrame(in: bounds)
            blur.frame = cardBox.bounds
            let textHeight: CGFloat = 100
            scnView.frame = CGRect(
                x: 0, y: textHeight, width: cardBox.bounds.width, height: cardBox.bounds.height - textHeight)
            info?.frame = CGRect(x: 24, y: 0, width: cardBox.bounds.width - 48, height: textHeight - 8)
        case .full:
            scnView.frame = bounds
            let shadeHeight = bounds.height * LockScreenGeometry.topShadeFraction
            shade.frame = CGRect(x: 0, y: bounds.height - shadeHeight, width: bounds.width, height: shadeHeight)
            shadeGradient.frame = shade.bounds
            info?.frame = CGRect(x: 24, y: 24, width: min(420, max(0, bounds.width - 48)), height: 130)
            applyMask()
        }
        if scnView.bounds.width > 0, scnView.bounds.height > 0 {
            spinScene?.viewportDidChange(aspect: scnView.bounds.width / scnView.bounds.height)
        }
    }

    private func applyMask() {
        guard bounds.size != maskSize, bounds.width > 0, bounds.height > 0 else { return }
        maskSize = bounds.size
        guard let image = LockScreenGeometry.maskImage(size: bounds.size) else { return }
        let mask = CALayer()
        mask.frame = bounds
        mask.contents = image
        mask.contentsGravity = .resize
        layer?.mask = mask
    }

    // MARK: Updates

    private var sceneKind: SceneKind {
        currentLayout == .card ? .turntable : env.settings.scene
    }

    private func currentInput() -> SceneInput {
        let settings = env.settings, store = env.store
        let card = currentLayout == .card
        let kind = sceneKind
        return SceneInput.make(
            snapshot: store.snapshot, artwork: store.artwork, recents: store.recents,
            framing: card || !kind.supportsFraming ? .mid : settings.framing,
            transparent: card, hideArtWhenPaused: settings.hideArtWhenPaused)
    }

    private var renderPaused: Bool {
        currentLayout == .full && RenderPolicy.isPaused(scene: sceneKind, lowPower: env.power.isLowPower)
    }

    private func handleChange() {
        guard let scnView, currentLayout != nil else { return }
        let kind = sceneKind
        if presentedKind != kind || spinScene == nil {
            let made = SceneRegistry.make(kind)
            spinScene = made
            presentedKind = kind
            if scnView.bounds.width > 0, scnView.bounds.height > 0 {
                made.viewportDidChange(aspect: scnView.bounds.width / scnView.bounds.height)
            }
            made.apply(currentInput(), animated: false)
            scnView.scene = made.scene
            scnView.pointOfView = made.pointOfView
        } else {
            applyInput()
        }
        let paused = renderPaused
        spinScene?.scene.isPaused = paused
        if paused {
            scnView.isPlaying = false
            scnView.rendersContinuously = false
            scnView.needsDisplay = true
        } else {
            scnView.preferredFramesPerSecond = currentLayout == .card ? 30 : RenderPolicy.preferredFramesPerSecond(lowPower: env.power.isLowPower)
            scnView.isPlaying = true
        }
    }

    private func applyInput() {
        guard let spinScene, currentLayout != nil else { return }
        spinScene.apply(currentInput(), animated: !renderPaused)
        if renderPaused { scnView?.needsDisplay = true }
    }
}

/// The overlay window: created once, delegated to the SkyLight space once, reused.
final class LockScreenOverlay {
    private var window: LockScreenPanel?
    private let content = LockScreenContentView(frame: .zero)
    private var delegated = false
    private var hideToken = 0
    /// True from `hide()` until the fade ends or `show()` runs again.
    private var hiding = false

    var isShown: Bool { content.isAttached && !hiding }
    var layout: LockScreenLayout? { content.currentLayout }

    /// Shows the overlay in `layout` on `screen`, or switches its layout.
    func show(layout: LockScreenLayout, on screen: NSScreen) {
        hideToken += 1
        hiding = false
        guard SkyLight.shared != nil else { return }
        let window = ensureWindow(screen: screen)
        if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
        content.frame = CGRect(origin: .zero, size: screen.frame.size)
        let wasHidden = !window.isVisible || window.alphaValue < 0.01
        content.attach(layout: layout)
        content.layoutSubtreeIfNeeded()
        window.orderFrontRegardless()
        if !delegated {
            SkyLight.shared?.delegate(window)
            delegated = true
        }
        if wasHidden {
            window.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.4
                window.animator().alphaValue = 1
            }
        } else {
            window.alphaValue = 1
        }
    }

    func reposition(on screen: NSScreen) {
        guard let window, isShown else { return }
        window.setFrame(screen.frame, display: true)
        content.frame = CGRect(origin: .zero, size: screen.frame.size)
    }

    /// Fades out, then stops rendering and releases the scene.
    func hide() {
        guard let window, isShown else { return }
        hideToken += 1
        hiding = true
        let token = hideToken
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.hideToken == token else { return }
            self.hiding = false
            window.orderOut(nil)
            self.content.detach()
        })
    }

    private func ensureWindow(screen: NSScreen) -> LockScreenPanel {
        if let window { return window }
        let window = LockScreenPanel(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.canBecomeVisibleWithoutLogin = true
        window.animationBehavior = .none
        window.alphaValue = 0
        window.contentView = content
        self.window = window
        return window
    }
}
