// CORE (owned by the architect). Do not edit in a package.
import CoreGraphics
import Foundation

/// What the player is doing right now.
enum PlaybackStatus: String, Equatable {
    case playing, paused, stopped
}

/// Where the now-playing data comes from.
enum PlaybackSource: String, Equatable {
    /// The Spotify desktop app is running and answers AppleScript.
    case spotify
    /// The Music app (Apple Music) is running and answers AppleScript.
    case appleMusic
    /// No supported player is the source. Spin plays its built-in records (spec §7).
    case standalone
}

struct Track: Equatable, Identifiable {
    /// Spotify URI ("spotify:track:..."), Apple Music persistent ID, or "builtin:<index>".
    var id: String
    var title: String
    var artist: String
    var album: String
    /// Seconds. 0 means unknown. (Spotify reports milliseconds; the bridge converts.)
    var duration: TimeInterval
    var artworkURL: URL?

    /// Stable identity of the cover art, used to dedupe the recents stack.
    var albumKey: String {
        if let artworkURL { return artworkURL.absoluteString }
        return "\(artist)|\(album)"
    }
}

/// One sample of player state. `position` was true at `sampledAt`; use
/// `position(at:)` to extrapolate between samples (polls are ~1 s apart).
struct PlaybackSnapshot: Equatable {
    var source: PlaybackSource
    var status: PlaybackStatus
    var track: Track?
    /// Seconds into the track at `sampledAt`.
    var position: TimeInterval
    var sampledAt: Date

    static let idle = PlaybackSnapshot(
        source: .standalone, status: .stopped, track: nil, position: 0, sampledAt: .distantPast)

    var isPlaying: Bool { status == .playing }

    /// Position in seconds at `now`, advancing only while playing, clamped to the duration.
    func position(at now: Date = Date()) -> TimeInterval {
        var value = position
        if status == .playing {
            value += max(0, now.timeIntervalSince(sampledAt))
        }
        let duration = track?.duration ?? 0
        if duration > 0 { value = min(value, duration) }
        return max(0, value)
    }

    /// 0...1 fraction of the track at `now`. 0 when the duration is unknown.
    func progress(at now: Date = Date()) -> Double {
        guard let duration = track?.duration, duration > 0 else { return 0 }
        return min(1, max(0, position(at: now) / duration))
    }
}

/// A square album cover ready to be used as a texture or shown in SwiftUI.
/// Equality is by `id` only, so diffing never compares pixels.
struct Cover: Identifiable, Equatable {
    /// `Track.albumKey` for real covers, "builtin:<index>" for built-in ones.
    let id: String
    let image: CGImage

    static func == (lhs: Cover, rhs: Cover) -> Bool { lhs.id == rhs.id }
}

/// Transport commands the UI can send. Routed by `NowPlayingStore.perform`.
enum PlaybackCommand: Equatable {
    case playPause, next, previous
}

/// Implemented by the playback package (`PlaybackCoordinator`).
protocol PlaybackCommandHandler: AnyObject {
    func perform(_ command: PlaybackCommand)
}
