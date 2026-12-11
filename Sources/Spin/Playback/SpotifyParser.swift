// PACKAGE: playback. Pure parsing of the Spotify AppleScript results (spec 5.3).
import Foundation

/// One decoded script result. `track` is only set by the full read.
struct SpotifyReading: Equatable {
    var status: PlaybackStatus
    /// Seconds.
    var position: TimeInterval
    /// Empty means "no current track".
    var trackID: String
    var track: Track?
}

enum SpotifyParser {
    /// Decodes the light result `{state, position, id}` (3 items) or the full
    /// result `{state, position, duration ms, id, name, artist, album, url}` (8 items).
    /// Reads typed list items, never a string form, so locale does not matter.
    static func parse(_ descriptor: NSAppleEventDescriptor) -> SpotifyReading? {
        let count = descriptor.numberOfItems
        guard count == 3 || count == 8 else { return nil }
        func item(_ index: Int) -> NSAppleEventDescriptor? { descriptor.atIndex(index) }

        guard let stateItem = item(1), let positionItem = item(2) else { return nil }
        let status: PlaybackStatus
        switch stateItem.int32Value {
        case 1: status = .playing
        case 2: status = .paused
        default: status = .stopped
        }
        let position = max(0, positionItem.doubleValue)

        if count == 3 {
            let id = item(3)?.stringValue ?? ""
            return SpotifyReading(
                status: id.isEmpty ? .stopped : status, position: position, trackID: id, track: nil)
        }

        let id = item(4)?.stringValue ?? ""
        guard !id.isEmpty else {
            return SpotifyReading(status: .stopped, position: position, trackID: "", track: nil)
        }
        // Duration arrives in milliseconds, despite Spotify's dictionary.
        let milliseconds = Double(item(3)?.int32Value ?? 0)
        let track = Track(
            id: id,
            title: item(5)?.stringValue ?? "",
            artist: item(6)?.stringValue ?? "",
            album: item(7)?.stringValue ?? "",
            duration: max(0, milliseconds / 1000),
            artworkURL: artworkURL(from: item(8)?.stringValue ?? ""))
        return SpotifyReading(status: status, position: position, trackID: id, track: track)
    }

    /// Only http(s) URLs are usable; local files report something else or nothing.
    static func artworkURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed),
            let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return nil }
        return url
    }

    static func snapshot(
        from reading: SpotifyReading, track: Track?, sampledAt: Date, source: PlaybackSource = .spotify
    ) -> PlaybackSnapshot {
        PlaybackSnapshot(
            source: source,
            status: track == nil ? .stopped : reading.status,
            track: track,
            position: reading.position,
            sampledAt: sampledAt)
    }
}
