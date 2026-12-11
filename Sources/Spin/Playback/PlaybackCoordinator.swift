// PACKAGE: playback. Feeds NowPlayingStore from Spotify or the standalone player.
import Foundation

/// Feeds `NowPlayingStore` from Spotify when it is running and from the
/// built-in standalone player when it is not, and executes transport commands.
/// Main thread only. Created and started by `AppEnvironment.start()`.
final class PlaybackCoordinator: PlaybackCommandHandler {
    private let store: NowPlayingStore
    private let loader: ArtworkLoader
    private let artwork: ArtworkController
    private let recents: PlaybackRecentsStore
    private let bridge: SpotifyBridge
    private let player: StandalonePlayer
    private var started = false

    convenience init(store: NowPlayingStore) {
        self.init(store: store, runner: SpotifyAppleScriptRunner(), isRunning: SpotifyRunning.isRunning)
    }

    /// Dependencies are injectable so tests can run without Spotify.
    init(
        store: NowPlayingStore,
        runner: SpotifyScriptRunning,
        isRunning: @escaping () -> Bool,
        artworkDirectory: URL = ArtworkLoader.defaultDirectory,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        loader = ArtworkLoader(directory: artworkDirectory)
        artwork = ArtworkController(store: store, loader: loader)
        recents = PlaybackRecentsStore(store: store, loader: loader, defaults: defaults)
        bridge = SpotifyBridge(store: store, runner: runner, isRunning: isRunning, now: now)
        player = StandalonePlayer(
            now: now,
            publish: { [weak store] in store?.update($0) },
            showRecord: { [weak store] in store?.showArtwork(BuiltInArtwork.coverItem($0)) })

        bridge.onActiveChanged = { [weak self] active in
            guard let self else { return }
            if active {
                self.player.freeze()
            } else {
                self.artwork.cancel()
                self.player.resume()
            }
        }
        bridge.onTrackChanged = { [weak self] track in self?.artwork.show(for: track) }
    }

    /// Begin tracking. Idempotent.
    func start() {
        guard !started else { return }
        started = true
        loader.prune()
        recents.restoreAndObserve()
        // The first outcome of the bridge decides who owns the store.
        bridge.start()
    }

    /// False while no Spin surface can be seen; Spotify polling then slows down.
    func setObserved(_ value: Bool) {
        bridge.setObserved(value)
    }

    /// Stop timers and observers.
    func stop() {
        guard started else { return }
        started = false
        bridge.stop()
        player.freeze()
        recents.stop()
    }

    func perform(_ command: PlaybackCommand) {
        if bridge.isActive {
            if !bridge.send(command) { bridge.pollNow() }
        } else {
            player.perform(command)
        }
    }
}
