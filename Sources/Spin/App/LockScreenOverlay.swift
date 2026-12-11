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
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.45))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// Holds the SCNView, the clock and the text block. `attach` builds everything,
/// `detach` releases the scene and the SwiftUI views, so nothing renders while unlocked.
final class LockScreenContentView: NSView {
    private let env = AppEnvironment.shared
    private var scnView: SCNView?
    private var info: NSHostingView<LockScreenInfoView>?
    private var spinScene: SpinScene?
    private var presentedKind: SceneKind?
    private var cancellables = Set<AnyCancellable>()
    private var progressTimer: Timer?
    private var lastInput: SceneInput?
    private var animatingUntil = Date.distantPast
    private var settleTimer: Timer?
    private var maskState: (size: CGSize, others: [CGRect], blended: Bool)?
    /// True when our still is the wallpaper, so the password hole can have a wide soft edge.
    private var blended = false
    /// Rects of other apps' lock screen windows, in this view's coordinates.
    private var otherHoles: [CGRect] = []
    private(set) var framesPerSecond = 30

    private let clock = LockScreenClockView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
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
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            // Progress only moves while the record spins.
            if self?.lastInput?.isSpinning == true { self?.applyInput() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer

        let host = NSHostingView(rootView: LockScreenInfoView(store: env.store))
        host.sceneBridgingOptions = []
        info = host
        addSubview(view)
        addSubview(clock)
        addSubview(host)
        clock.start()
        needsLayout = true
        handleChange()
    }

    /// Stops rendering and releases the scene, the SCNView and the text views.
    func detach() {
        cancellables.removeAll()
        progressTimer?.invalidate()
        progressTimer = nil
        settleTimer?.invalidate()
        settleTimer = nil
        lastInput = nil
        animatingUntil = .distantPast
        clock.stop()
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
        clock.removeFromSuperview()
        layer?.mask = nil
        maskState = nil
    }

    /// Chooses the wide soft password hole (our still is the wallpaper) or the tight one.
    func setBlended(_ value: Bool) {
        guard blended != value else { return }
        blended = value
        if scnView != nil { applyMask() }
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
        clock.frame = bounds
        clock.needsDisplay = true
        info?.frame = CGRect(x: 24, y: 24, width: min(420, max(0, bounds.width - 48)), height: 130)
        applyMask()
        if scnView.bounds.width > 0, scnView.bounds.height > 0 {
            let aspect = scnView.bounds.width / scnView.bounds.height
            if aspect != lastLayoutAspect {
                lastLayoutAspect = aspect
                spinScene?.viewportDidChange(aspect: aspect)
                // A paused (idle) view would keep a frame at the old aspect: render it again.
                beginAnimating()
                updateRenderingState()
            }
        }
    }
    private var lastLayoutAspect: CGFloat = 0

    /// One layer mask: the password area and every other window are clear.
    private func applyMask() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if let maskState, maskState.size == bounds.size, maskState.blended == blended,
            !LockScreenHoles.changed(maskState.others, otherHoles) { return }
        maskState = (bounds.size, otherHoles, blended)
        let holes = LockScreenGeometry.holes(in: bounds, others: otherHoles, blended: blended)
        guard let image = LockScreenGeometry.maskImage(size: bounds.size, holes: holes) else { return }
        let mask = CALayer()
        mask.frame = bounds
        mask.contents = image
        mask.contentsGravity = .resize
        layer?.mask = mask
    }

    // MARK: Updates

    private func currentInput() -> SceneInput {
        LockScreenSceneBuilder.input(settings: env.settings, store: env.store)
    }

    private func handleChange() {
        guard let scnView else { return }
        let kind = env.settings.scene
        let input = currentInput()
        if presentedKind != kind || spinScene == nil
            || lastInput.map({ SpinRenderState.differsBeyondProgress($0, input) }) ?? true {
            beginAnimating()
        }
        lastInput = input
        if presentedKind != kind || spinScene == nil {
            // The same builder as the wallpaper still behind the holes (spec §9.7).
            let aspect = scnView.bounds.height > 0 ? scnView.bounds.width / scnView.bounds.height : nil
            let made = LockScreenSceneBuilder.make(kind: kind, aspect: aspect, input: currentInput())
            spinScene = made
            presentedKind = kind
            scnView.scene = made.scene
            scnView.pointOfView = made.pointOfView
        } else {
            applyInput()
        }
        updateRenderingState()
    }

    /// Keep rendering for `RenderPolicy.settleTime` so an animated change can finish.
    private func beginAnimating() {
        animatingUntil = Date().addingTimeInterval(RenderPolicy.settleTime)
        settleTimer?.invalidate()
        let timer = Timer(timeInterval: RenderPolicy.settleTime + 0.05, repeats: false) { [weak self] _ in
            self?.updateRenderingState()
        }
        RunLoop.main.add(timer, forMode: .common)
        settleTimer = timer
    }

    /// Spec §9.7 keeps the rooms live in Low Power Mode, so the policy never pauses here.
    /// A settled idle record pauses the view; the lock clock has its own timer.
    private func updateRenderingState() {
        guard let scnView else { return }
        let state = SpinRenderState.decide(
            policyPaused: false, windowVisible: true, transitioning: false, lowPower: false,
            spinning: lastInput?.isSpinning ?? false, animating: Date() < animatingUntil)
        spinScene?.scene.isPaused = state.isPaused
        scnView.preferredFramesPerSecond = framesPerSecond
        scnView.isPlaying = !state.isPaused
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

    /// True when our still is the wallpaper, so the password hole may be wide and soft.
    func setBlended(_ value: Bool) { content.setBlended(value) }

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
        window.level = NSWindow.Level(rawValue: LockScreenDebug.windowLevel())
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.canBecomeVisibleWithoutLogin = true
        window.animationBehavior = .none
        window.alphaValue = 0
        window.contentView = content
        self.window = window
        return window
    }
}
