// PACKAGE: playback. Feeds NowPlayingStore from Spotify, Apple Music or the standalone player.
import Foundation

/// Feeds `NowPlayingStore` from the chosen player app (spec 5.7) and from the built-in
/// standalone player when none is the source, and executes transport commands.
/// Main thread only. Created and started by `AppEnvironment.start()`.
final class PlaybackCoordinator: PlaybackCommandHandler {
    private let store: NowPlayingStore
    private let loader: ArtworkLoader
    private let artwork: ArtworkController
    private let recents: PlaybackRecentsStore
    private let bridges: [PlayerApp: SpotifyBridge]
    private let player: StandalonePlayer
    private let musicArtwork: AppleMusicArtworkProvider
    private var started = false

    private var setting: MusicSourceSetting
    /// The app that feeds the store now; nil = standalone.
    private(set) var activeApp: PlayerApp?
    private var lastActive: PlayerApp?
    private var settled = false

    convenience init(store: NowPlayingStore) {
        self.init(
            store: store,
            runner: SpotifyAppleScriptRunner(app: .spotify), isRunning: SpotifyRunning.isRunning,
            musicRunner: SpotifyAppleScriptRunner(app: .appleMusic), musicIsRunning: AppleMusicRunning.isRunning)
    }

    /// Dependencies are injectable so tests can run without Spotify or Music. By default the
    /// Apple Music side is closed, so a test never talks to a real Music app.
    init(
        store: NowPlayingStore,
        runner: SpotifyScriptRunning,
        isRunning: @escaping () -> Bool,
        musicRunner: SpotifyScriptRunning = NullScriptRunner(),
        musicIsRunning: @escaping () -> Bool = { false },
        sourceSetting: MusicSourceSetting = .auto,
        artworkDirectory: URL = ArtworkLoader.defaultDirectory,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        setting = sourceSetting
        loader = ArtworkLoader(directory: artworkDirectory)
        artwork = ArtworkController(store: store, loader: loader)
        recents = PlaybackRecentsStore(store: store, loader: loader, defaults: defaults)
        let spotify = SpotifyBridge(store: store, app: .spotify, runner: runner, isRunning: isRunning, now: now)
        let music = SpotifyBridge(
            store: store, app: .appleMusic, runner: musicRunner, isRunning: musicIsRunning, now: now)
        bridges = [.spotify: spotify, .appleMusic: music]
        musicArtwork = AppleMusicArtworkProvider { [weak music] trackID, completion in
            guard let music else { completion(nil); return }
            music.readEmbeddedArtwork(trackID: trackID, completion: completion)
        }
        player = StandalonePlayer(
            now: now,
            publish: { [weak store] in store?.update($0) },
            showRecord: { [weak store] in store?.showArtwork(BuiltInArtwork.coverItem($0)) })

        for (app, bridge) in bridges {
            bridge.setPublishing(false)
            bridge.onActiveChanged = { [weak self] _ in self?.evaluate() }
            bridge.onStatusChanged = { [weak self] in self?.evaluate() }
            bridge.onPermissionDeniedChanged = { [weak self] _ in self?.updatePermissionFlag() }
            bridge.onTrackChanged = { [weak self] track in
                self?.artwork.show(for: track, provider: app == .appleMusic ? self?.musicArtwork : nil)
            }
        }
    }

    /// Begin tracking. Idempotent.
    func start() {
        guard !started else { return }
        started = true
        loader.prune()
        recents.restoreAndObserve()
        for app in PlayerApp.allCases where isEnabled(app) { bridges[app]?.start() }
        // The first outcomes of the enabled bridges decide who owns the store.
        evaluate()
    }

    /// False while no Spin surface can be seen; polling then slows down.
    func setObserved(_ value: Bool) {
        bridges.values.forEach { $0.setObserved(value) }
    }

    /// Menu setting "Music Source" (spec 5.7). A switched-off app is not polled at all, so
    /// it cannot raise a permission prompt.
    func setSourceSetting(_ value: MusicSourceSetting) {
        guard value != setting else { return }
        setting = value
        guard started else { return }
        for app in PlayerApp.allCases {
            guard let bridge = bridges[app] else { continue }
            if isEnabled(app) {
                bridge.start()
            } else if bridge.started {
                bridge.stop()
                bridge.deactivate()
            }
        }
        settled = false
        evaluate()
        updatePermissionFlag()
    }

    /// Stop timers and observers.
    func stop() {
        guard started else { return }
        started = false
        bridges.values.forEach { $0.stop() }
        player.freeze()
        recents.stop()
    }

    func perform(_ command: PlaybackCommand) {
        if let app = activeApp, let bridge = bridges[app] {
            if !bridge.send(command) { bridge.pollNow() }
        } else {
            player.perform(command)
        }
    }

    // MARK: Source choice

    private func isEnabled(_ app: PlayerApp) -> Bool {
        switch setting {
        case .auto: return true
        case .spotify: return app == .spotify
        case .appleMusic: return app == .appleMusic
        }
    }

    private func candidate(_ app: PlayerApp) -> SourceCandidate? {
        guard isEnabled(app), let bridge = bridges[app], bridge.isActive, let snapshot = bridge.latestSnapshot
        else { return nil }
        return SourceCandidate(
            status: snapshot.status, hasTrack: snapshot.track != nil, playingSince: bridge.playingSince)
    }

    /// Re-decides the source. Waits until every enabled bridge has reported once, so a slow
    /// first poll never makes the standalone records flash.
    private func evaluate() {
        guard started else { return }
        let enabled = PlayerApp.allCases.filter(isEnabled)
        guard enabled.allSatisfy({ bridges[$0]?.hasReported ?? true }) else { return }
        let choice = SourceSelector.choose(
            setting: setting, spotify: candidate(.spotify), appleMusic: candidate(.appleMusic),
            lastActive: lastActive)
        if let choice { lastActive = choice }
        guard !settled || choice != activeApp else { return }
        settled = true
        activeApp = choice
        if let choice {
            player.freeze()
            // Silence the others first so only one bridge writes the store.
            for app in PlayerApp.allCases where app != choice { bridges[app]?.setPublishing(false) }
            bridges[choice]?.setPublishing(true)
        } else {
            bridges.values.forEach { $0.setPublishing(false) }
            artwork.cancel()
            player.resume()
        }
        updatePermissionFlag()
    }

    /// One flag for the menu and overlay. With Auto, a denied app only counts while it matters:
    /// when the other app is the source, its denial stays quiet.
    private func updatePermissionFlag() {
        let denied = PlayerApp.allCases.contains { app in
            guard isEnabled(app), bridges[app]?.denied == true else { return false }
            return setting != .auto || activeApp == nil
        }
        store.setPermissionDenied(denied)
    }
}
