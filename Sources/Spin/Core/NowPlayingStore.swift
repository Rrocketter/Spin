// CORE (owned by the architect). Do not edit in a package.
import Combine
import Foundation

/// Single source of truth for what is playing. Main thread only.
///
/// Writers: the playback package only (`PlaybackCoordinator`).
/// Readers: overlay, menu, and `AppEnvironment.sceneInput()`.
final class NowPlayingStore: ObservableObject {
    static let maxRecents = 5

    @Published private(set) var snapshot: PlaybackSnapshot = .idle
    /// Cover of the current record. The playback package keeps this non-nil
    /// once started (built-in cover when there is no real one). While new art
    /// downloads it keeps the previous cover, then swaps.
    @Published private(set) var artwork: Cover?
    /// Previously shown covers, newest first, never containing `artwork`.
    @Published private(set) var recents: [Cover] = []
    /// True while macOS refuses Spin's Apple events to Spotify (spec §5.6).
    /// The overlay and the menu show how to grant access.
    @Published private(set) var permissionDenied = false

    weak var commandHandler: PlaybackCommandHandler?

    /// Publish a new player sample. Call on every state change and about once
    /// per second while playing.
    func update(_ newSnapshot: PlaybackSnapshot) {
        dispatchPrecondition(condition: .onQueue(.main))
        if newSnapshot != snapshot { snapshot = newSnapshot }
    }

    /// Show `cover` as the current record. The cover it replaces moves to the
    /// top of `recents` (deduped by id, capped at `maxRecents`).
    func showArtwork(_ cover: Cover) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard cover != artwork else { return }
        var list = recents
        if let previous = artwork { list.insert(previous, at: 0) }
        recents = Self.normalised(list, excluding: cover.id)
        artwork = cover
    }

    /// Replace the recents stack (restore from disk, or seed with built-in covers).
    func setRecents(_ covers: [Cover]) {
        dispatchPrecondition(condition: .onQueue(.main))
        let list = Self.normalised(covers, excluding: artwork?.id)
        if list != recents { recents = list }
    }

    func setPermissionDenied(_ denied: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        if permissionDenied != denied { permissionDenied = denied }
    }

    /// Send a transport command to whichever player is active.
    func perform(_ command: PlaybackCommand) {
        commandHandler?.perform(command)
    }

    private static func normalised(_ covers: [Cover], excluding currentID: String?) -> [Cover] {
        var seen = Set<String>()
        var result: [Cover] = []
        for cover in covers where cover.id != currentID && seen.insert(cover.id).inserted {
            result.append(cover)
            if result.count == maxRecents { break }
        }
        return result
    }
}
