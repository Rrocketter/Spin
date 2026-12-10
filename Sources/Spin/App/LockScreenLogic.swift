// PACKAGE: app-shell. Pure rules for the lock screen still (spec §9.7): what
// triggers a new picture, the files it is written to, and the bookkeeping that
// lets us put the user's own wallpaper back. No AppKit side effects, so tests reach it.
import Foundation

/// A desktop picture setting, stored so it can be put back.
struct WallpaperRecord: Equatable {
    var url: URL
    /// `NSImageScaling` raw value.
    var scaling: Int
    var allowClipping: Bool
    /// sRGB red, green, blue, alpha, or nil.
    var fill: [Double]?

    fileprivate var dictionary: [String: Any] {
        var result: [String: Any] = ["url": url.absoluteString, "scaling": scaling, "clip": allowClipping]
        if let fill { result["fill"] = fill }
        return result
    }

    init(url: URL, scaling: Int, allowClipping: Bool, fill: [Double]?) {
        self.url = url
        self.scaling = scaling
        self.allowClipping = allowClipping
        self.fill = fill
    }

    fileprivate init?(dictionary: [String: Any]) {
        guard let text = dictionary["url"] as? String, let url = URL(string: text) else { return nil }
        self.init(
            url: url, scaling: dictionary["scaling"] as? Int ?? 0,
            allowClipping: dictionary["clip"] as? Bool ?? true, fill: dictionary["fill"] as? [Double])
    }
}

/// The user's own desktop pictures, one per screen, in UserDefaults.
/// A file inside our own folder is never recorded as an original.
struct OriginalWallpaperStore {
    static let key = "lockScreenOriginalWallpapers"
    let defaults: UserDefaults
    /// Our output folder.
    let folder: URL

    init(defaults: UserDefaults = .standard, folder: URL = LockScreenFiles.defaultDirectory) {
        self.defaults = defaults
        self.folder = folder
    }

    /// True when `url` is a file inside our folder.
    func isOurs(_ url: URL) -> Bool {
        Self.path(url).hasPrefix(Self.path(folder) + "/")
    }

    private static func path(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    var screenKeys: [String] { Array(all.keys) }

    func original(for screen: String) -> WallpaperRecord? { all[screen] }

    /// Saves `current` as the original of `screen` unless it is one of our files.
    /// A newer foreign picture replaces the older record: the user changed it.
    /// Returns true when it was saved.
    @discardableResult
    func recordIfForeign(_ current: WallpaperRecord, screen: String) -> Bool {
        guard !isOurs(current.url) else { return false }
        var records = all
        guard records[screen] != current else { return false }
        records[screen] = current
        save(records)
        return true
    }

    /// Screens whose current picture is ours and whose original is known.
    func screensToRestore(current: [String: URL]) -> [String] {
        current.filter { isOurs($0.value) && original(for: $0.key) != nil }.map(\.key).sorted()
    }

    private var all: [String: WallpaperRecord] {
        let stored = defaults.dictionary(forKey: Self.key) as? [String: [String: Any]] ?? [:]
        return stored.compactMapValues(WallpaperRecord.init(dictionary:))
    }

    private func save(_ records: [String: WallpaperRecord]) {
        defaults.set(records.mapValues(\.dictionary), forKey: Self.key)
    }
}

/// Where the stills go and how many are kept.
enum LockScreenFiles {
    static let keep = 2
    static let prefix = "spin-"

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Spin/LockScreen", isDirectory: true)
    }

    /// A name that has never been used: macOS caches desktop pictures by URL.
    /// The zero padded milliseconds sort in time order.
    static func newFileURL(in directory: URL, now: Date = Date()) -> URL {
        let millis = String(format: "%015ld", Int(now.timeIntervalSince1970 * 1000))
        let unique = UUID().uuidString.prefix(8).lowercased()
        return directory.appendingPathComponent("\(prefix)\(millis)-\(unique).png")
    }

    /// Deletes all but the newest `keep` stills. Returns the deleted files.
    @discardableResult
    static func rotate(in directory: URL, keep: Int = LockScreenFiles.keep) -> [URL] {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let stills = files
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        var removed: [URL] = []
        for file in stills.dropFirst(keep) where (try? manager.removeItem(at: file)) != nil {
            removed.append(file)
        }
        return removed
    }
}

/// When to render a new still.
enum LockScreenPlan {
    static let debounce: TimeInterval = 2
    static let minimumInterval: TimeInterval = 2

    /// What makes one still differ from the next.
    struct Key: Equatable {
        var scene: SceneKind
        var framing: Framing
        var trackID: String?
        var artworkID: String?
        /// The tonearm sits on the record or off it.
        var isSpinning: Bool
    }

    /// The cover is final: it is the real one, its stand-in after a failed load,
    /// or the built-in cover of a standalone record.
    static func artworkSettled(snapshot: PlaybackSnapshot, artwork: Cover?) -> Bool {
        guard let artwork else { return false }
        guard snapshot.source == .spotify, let track = snapshot.track else { return true }
        return artwork.id == track.albumKey || artwork.id == ArtworkController.fallbackID(for: track.albumKey)
    }

    /// Seconds to wait before rendering: the debounce, and never less than
    /// `minimumInterval` after the previous render started.
    static func delay(now: Date, lastRender: Date?) -> TimeInterval {
        guard let lastRender else { return debounce }
        return max(debounce, lastRender.addingTimeInterval(minimumInterval).timeIntervalSince(now))
    }
}
