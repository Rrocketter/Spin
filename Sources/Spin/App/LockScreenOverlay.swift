// PACKAGE: app-shell. The live lock screen overlay (spec §9.7): a window that is
// never key, never main and ignores the mouse, a content view with the full
// screen scene and its mask, and the SwiftUI text block. Main thread only.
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

/// Holds the SCNView, the top shade and the text block. `attach` builds everything,
/// `detach` releases the scene and the SwiftUI views, so nothing renders while unlocked.
final class LockScreenContentView: NSView {
    private let env = AppEnvironment.shared
    private var scnView: SCNView?
    private var info: NSHostingView<LockScreenInfoView>?
    private var spinScene: SpinScene?
    private var presentedKind: SceneKind?
    private var cancellables = Set<AnyCancellable>()
    private var progressTimer: Timer?
    private var maskState: (size: CGSize, others: [CGRect])?
    /// Rects of other apps' lock screen windows, in this view's coordinates.
    private var otherHoles: [CGRect] = []
    private(set) var framesPerSecond = 30

    private let shade = NSView()
    private let shadeGradient = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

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

    /// Starts rendering at `fps`. Safe to call again to change the rate.
    func attach(framesPerSecond fps: Int) {
        framesPerSecond = fps
        if scnView != nil {
            handleChange()
            return
        }
        let view = SCNView(frame: bounds)
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .black
        view.layer?.isOpaque = true
        scnView = view
        env.changes
            .sink { [weak self] in self?.handleChange() }
            .store(in: &cancellables)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.applyInput() }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer

        let host = NSHostingView(rootView: LockScreenInfoView(store: env.store, boxed: true))
        host.sceneBridgingOptions = []
        info = host
        addSubview(view)
        addSubview(shade)
        addSubview(host)
        needsLayout = true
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
        shade.removeFromSuperview()
        layer?.mask = nil
        maskState = nil
    }

    /// Sets the clear holes for other apps' lock screen windows and redraws the mask.
    func setOtherHoles(_ rects: [CGRect]) {
        otherHoles = rects
        if scnView != nil { applyMask() }
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        guard let scnView else { return }
        scnView.frame = bounds
        let shadeHeight = bounds.height * LockScreenGeometry.topShadeFraction
        shade.frame = CGRect(x: 0, y: bounds.height - shadeHeight, width: bounds.width, height: shadeHeight)
        shadeGradient.frame = shade.bounds
        info?.frame = CGRect(x: 24, y: 24, width: min(420, max(0, bounds.width - 48)), height: 130)
        applyMask()
        if scnView.bounds.width > 0, scnView.bounds.height > 0 {
            spinScene?.viewportDidChange(aspect: scnView.bounds.width / scnView.bounds.height)
        }
    }

    /// One layer mask: the password area and every other window are clear.
    private func applyMask() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if let maskState, maskState.size == bounds.size, !LockScreenHoles.changed(maskState.others, otherHoles) { return }
        maskState = (bounds.size, otherHoles)
        let holes = LockScreenGeometry.holes(in: bounds, others: otherHoles)
        guard let image = LockScreenGeometry.maskImage(size: bounds.size, holes: holes) else { return }
        let mask = CALayer()
        mask.frame = bounds
        mask.contents = image
        mask.contentsGravity = .resize
        layer?.mask = mask
    }

    // MARK: Updates

    private func currentInput() -> SceneInput {
        let settings = env.settings, store = env.store
        return SceneInput.make(
            snapshot: store.snapshot, artwork: store.artwork, recents: store.recents,
            framing: settings.scene.supportsFraming ? settings.framing : .mid,
            transparent: false, hideArtWhenPaused: settings.hideArtWhenPaused)
    }

    private func handleChange() {
        guard let scnView else { return }
        let kind = env.settings.scene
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
        spinScene?.scene.isPaused = false
        scnView.preferredFramesPerSecond = framesPerSecond
        scnView.isPlaying = true
    }

    private func applyInput() {
        guard let spinScene else { return }
        spinScene.apply(currentInput(), animated: true)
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
    var framesPerSecond: Int { content.framesPerSecond }

    /// Changes the render rate of a shown overlay.
    func setFramesPerSecond(_ fps: Int) {
        guard isShown, fps != content.framesPerSecond else { return }
        content.attach(framesPerSecond: fps)
    }

    /// Sets the clear holes for other apps' lock screen windows (content view coordinates).
    func setOtherHoles(_ rects: [CGRect]) { content.setOtherHoles(rects) }

    /// Shows the overlay on `screen` at `fps`.
    func show(on screen: NSScreen, framesPerSecond fps: Int) {
        hideToken += 1
        hiding = false
        guard SkyLight.shared != nil else { return }
        let window = ensureWindow(screen: screen)
        if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
        content.frame = CGRect(origin: .zero, size: screen.frame.size)
        let wasHidden = !window.isVisible || window.alphaValue < 0.01
        content.attach(framesPerSecond: fps)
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
