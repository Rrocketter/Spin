// PACKAGE: playback. STUB: keep every signature, replace the bodies.
// TODO(playback): Spotify bridge, standalone player, artwork loader (spec §5, §6, §7).
import Foundation

/// Feeds `NowPlayingStore` from Spotify when it is running and from the
/// built-in standalone player when it is not, and executes transport commands.
/// Main thread only. Created and started by `AppEnvironment.start()`.
final class PlaybackCoordinator: PlaybackCommandHandler {
    private let store: NowPlayingStore

    init(store: NowPlayingStore) {
        self.store = store
    }

    /// Begin tracking. Idempotent.
    func start() {
        // Stub: a fixed built-in record so the skeleton shows something.
        store.setRecents((1...3).map(BuiltInArtwork.coverItem))
        store.showArtwork(BuiltInArtwork.coverItem(0))
        store.update(
            PlaybackSnapshot(
                source: .standalone, status: .playing, track: BuiltInArtwork.track(0), position: 0,
                sampledAt: Date()))
    }

    /// Stop timers and observers.
    func stop() {}

    func perform(_ command: PlaybackCommand) {}
}
