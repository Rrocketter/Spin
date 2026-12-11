// CORE (owned by the architect). Do not edit in a package.
import Combine
import Foundation

/// Tracks macOS Low Power Mode. Main thread only.
/// For testing without changing the system setting, launch with the
/// environment variable `SPIN_SIMULATE_LOW_POWER=1`: `isLowPower` is then true.
final class PowerMonitor: ObservableObject {
    @Published private(set) var isLowPower: Bool
    private var observer: NSObjectProtocol?

    init() {
        let simulated = ProcessInfo.processInfo.environment["SPIN_SIMULATE_LOW_POWER"] == "1"
        isLowPower = simulated || ProcessInfo.processInfo.isLowPowerModeEnabled
        guard !simulated else { return }
        observer = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            let value = ProcessInfo.processInfo.isLowPowerModeEnabled
            if self?.isLowPower != value { self?.isLowPower = value }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}

/// Pointer state shared between the window (which owns the AppKit tracking
/// area) and the overlay (which shows the hover controls). Main thread only.
final class InteractionState: ObservableObject {
    /// True while the pointer is inside the Spin window. Written by the app shell.
    @Published var isHovering = false
    /// False when the window cannot receive mouse events at all (wallpaper
    /// mode, spec §9.2). The overlay then never shows hover controls.
    @Published var acceptsMouse = true
}

/// Pure rules for when and how fast to render (spec §11).
enum RenderPolicy {
    /// The two rooms stop rendering in Low Power Mode. The turntable keeps going.
    static func isPaused(scene: SceneKind, lowPower: Bool) -> Bool {
        lowPower && scene.pausesInLowPowerMode
    }

    /// How long after an animated change the scene keeps rendering. Covers the
    /// longest one-off motion (spin-down 1.8 s, tonearm return 1.6 s).
    static let settleTime: TimeInterval = 2.5

    /// Frame rate for a running scene. Wallpaper mode shows 30 fps by policy,
    /// except in Close framing (the label is large) and just after a change.
    static func preferredFramesPerSecond(
        lowPower: Bool, wallpaper: Bool = false, framing: Framing = .mid, animating: Bool = false
    ) -> Int {
        if lowPower { return 30 }
        if wallpaper && framing != .close && !animating { return 30 }
        return 60
    }
}

/// True while a person can see a Spin surface: the main window is live, or the
/// lock overlay shows. Written by the app shell only. Deliberately not merged
/// into `AppEnvironment.changes`.
final class PresenceState {
    private(set) var isObserved = true
    private var mainLive = true
    private var lockOverlayLive = false
    var onChange: ((Bool) -> Void)?

    func setMainLive(_ value: Bool) { mainLive = value; update() }
    func setLockOverlayLive(_ value: Bool) { lockOverlayLive = value; update() }

    private func update() {
        let observed = mainLive || lockOverlayLive
        guard observed != isObserved else { return }
        isObserved = observed
        onChange?(observed)
    }
}

/// Owns the shared objects and the glue between them. Main thread only.
/// The app shell calls `AppEnvironment.shared.start()` once at launch and
/// injects `settings`, `store`, `power` and `interaction` into SwiftUI with
/// `.environmentObject`.
final class AppEnvironment {
    static let shared = AppEnvironment()

    let settings: AppSettings
    let store: NowPlayingStore
    let power: PowerMonitor
    let interaction: InteractionState
    let presence = PresenceState()
    private(set) var playback: PlaybackCoordinator?
    private var sourceSubscription: AnyCancellable?

    init(defaults: UserDefaults = .standard) {
        settings = AppSettings(defaults: defaults)
        store = NowPlayingStore()
        power = PowerMonitor()
        interaction = InteractionState()
    }

    /// Starts playback tracking (Spotify, Apple Music or standalone). Idempotent.
    func start() {
        guard playback == nil else { return }
        let coordinator = PlaybackCoordinator(store: store)
        coordinator.setSourceSetting(settings.musicSource)
        sourceSubscription = settings.$musicSource.dropFirst()
            .sink { [weak coordinator] in coordinator?.setSourceSetting($0) }
        coordinator.setObserved(presence.isObserved)
        presence.onChange = { [weak coordinator] in coordinator?.setObserved($0) }
        store.commandHandler = coordinator
        playback = coordinator
        coordinator.start()
    }

    /// Fires on the main queue just after any setting, playback value or power
    /// state changed (also during menu tracking and window drags). Subscribers then read `sceneInput()` / `isRenderingPaused`.
    var changes: AnyPublisher<Void, Never> {
        Publishers.Merge3(
            settings.objectWillChange.map { _ in () },
            store.objectWillChange.map { _ in () },
            power.objectWillChange.map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .eraseToAnyPublisher()
    }

    /// Settings and power only: for subscribers that never read playback state,
    /// so a playback event does not wake them.
    var settingsChanges: AnyPublisher<Void, Never> {
        Publishers.Merge(
            settings.objectWillChange.map { _ in () },
            power.objectWillChange.map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .eraseToAnyPublisher()
    }

    /// The current input for whichever scene is showing.
    func sceneInput(at now: Date = Date()) -> SceneInput {
        SceneInput.make(
            snapshot: store.snapshot,
            artwork: store.artwork,
            recents: store.recents,
            framing: settings.effectiveFraming,
            transparent: settings.transparent,
            hideArtWhenPaused: settings.hideArtWhenPaused,
            now: now)
    }

    /// True when the visible scene must not render continuously (spec §11).
    var isRenderingPaused: Bool {
        RenderPolicy.isPaused(scene: settings.effectiveScene, lowPower: power.isLowPower)
    }
}
