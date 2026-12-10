// PACKAGE: bundle-art. STUB: keep every signature, replace the bodies.
// TODO(bundle-art): original procedural cover designs and record names (spec §7.2).
import AppKit
import CoreGraphics

/// Built-in records used when Spotify is not running, as padding for the
/// recents stack, and as the fallback for tracks without cover art.
/// All covers are drawn in code. Main thread only.
enum BuiltInArtwork {
    /// Number of distinct built-in records.
    static let count = 6

    private static var cache: [Int: CGImage] = [:]

    /// Square 1024 px cover. `index` wraps, so any integer is valid. Cached.
    static func cover(_ index: Int) -> CGImage {
        let slot = ((index % count) + count) % count
        if let cached = cache[slot] { return cached }
        let hue = CGFloat(slot) / CGFloat(count)
        let image = TextureKit.draw(width: 1024, height: 1024) { context in
            let top = NSColor(calibratedHue: hue, saturation: 0.55, brightness: 0.85, alpha: 1).cgColor
            let bottom = NSColor(calibratedHue: hue + 0.08, saturation: 0.7, brightness: 0.35, alpha: 1).cgColor
            let gradient = CGGradient(
                colorsSpace: TextureKit.sRGB, colors: [bottom, top] as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 1024, y: 1024), options: [])
            context.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
            context.fillEllipse(in: CGRect(x: 312, y: 312, width: 400, height: 400))
        }
        cache[slot] = image
        return image
    }

    /// `Cover` wrapper with id "builtin:<slot>".
    static func coverItem(_ index: Int) -> Cover {
        let slot = ((index % count) + count) % count
        return Cover(id: "builtin:\(slot)", image: cover(slot))
    }

    /// Track metadata for a built-in record: id "builtin:<slot>", no artwork URL,
    /// a duration between 150 and 260 seconds.
    static func track(_ index: Int) -> Track {
        let slot = ((index % count) + count) % count
        return Track(
            id: "builtin:\(slot)", title: "Side \(slot + 1)", artist: "Spin", album: "Built-in Records",
            duration: 180 + Double(slot) * 12, artworkURL: nil)
    }

    /// Deterministic built-in cover for a real track that has no usable art.
    /// Must be stable across launches (do not use `Hasher`).
    static func fallbackIndex(forKey key: String) -> Int {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        return Int(hash % UInt64(count))
    }
}
