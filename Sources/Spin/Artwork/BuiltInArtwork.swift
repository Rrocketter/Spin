// PACKAGE: bundle-art. Built-in records for standalone mode (spec §7.2).
import AppKit
import CoreGraphics

/// Built-in records used when Spotify is not running, as padding for the
/// recents stack, and as the fallback for tracks without cover art.
/// All covers are drawn in code. Main thread only.
enum BuiltInArtwork {
    /// Number of distinct built-in records.
    static let count = 6

    private static var cache: [Int: CGImage] = [:]

    /// Invented metadata, one entry per cover. Durations are in seconds.
    private static let records: [(title: String, artist: String, album: String, duration: TimeInterval)] = [
        ("Third Ring", "Mara Venn", "Orbit Lines", 187),
        ("Low Cloud Over Water", "Pale Harbor", "Slow Weather", 214),
        ("Slack Water", "Oskar Lind", "Tidework", 168),
        ("Interference", "Ivy Kestrel", "Contour", 243),
        ("Misprint", "Juniper & the Lamps", "Paper Moons", 201),
        ("Last Light on the Ridge", "Dune Atlas", "The Long Valley", 232),
    ]

    private static func slot(_ index: Int) -> Int { ((index % count) + count) % count }

    /// Square 1024 px cover. `index` wraps, so any integer is valid. Cached.
    static func cover(_ index: Int) -> CGImage {
        let slot = slot(index)
        if let cached = cache[slot] { return cached }
        let image = BuiltInCoverDesigns.render(slot: slot)
        cache[slot] = image
        return image
    }

    /// `Cover` wrapper with id "builtin:<slot>".
    static func coverItem(_ index: Int) -> Cover {
        let slot = slot(index)
        return Cover(id: "builtin:\(slot)", image: cover(slot))
    }

    /// Track metadata for a built-in record: id "builtin:<slot>", no artwork URL,
    /// a duration between 150 and 260 seconds.
    static func track(_ index: Int) -> Track {
        let slot = slot(index)
        let record = records[slot]
        return Track(
            id: "builtin:\(slot)", title: record.title, artist: record.artist, album: record.album,
            duration: record.duration, artworkURL: nil)
    }

    /// Deterministic built-in cover for a real track that has no usable art.
    /// Must be stable across launches (do not use `Hasher`).
    static func fallbackIndex(forKey key: String) -> Int {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        return Int(hash % UInt64(count))
    }
}
