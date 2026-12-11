// PACKAGE: playback. Persists and restores the recents stack (spec 6.3). Main thread only.
import Combine
import CoreGraphics
import Foundation

final class PlaybackRecentsStore {
    static let minimumCount = 3

    private let store: NowPlayingStore
    private let loader: ArtworkLoader
    private let defaults: UserDefaults
    private var cancellable: AnyCancellable?

    init(store: NowPlayingStore, loader: ArtworkLoader, defaults: UserDefaults = .standard) {
        self.store = store
        self.loader = loader
        self.defaults = defaults
    }

    var savedIDs: [String] { defaults.stringArray(forKey: SettingsKey.recentCoverIDs) ?? [] }

    /// Restores the saved stack, pads it, applies it, and then starts persisting changes.
    /// `completion` runs on main after `store.setRecents`.
    func restoreAndObserve(completion: (() -> Void)? = nil) {
        let ids = savedIDs
        resolve(ids) { [weak self] restored in
            guard let self else { return }
            // Covers that arrived while the restore ran (a first track) stay on top.
            let combined = self.store.recents + restored
            let current = self.store.artwork?.id
            self.store.setRecents(Self.padded(combined, currentID: current))
            self.cancellable = self.store.$recents.sink { [weak self] covers in
                self?.defaults.set(Self.persistable(covers), forKey: SettingsKey.recentCoverIDs)
            }
            // Persist the padded stack too, so the next launch starts from it.
            self.defaults.set(Self.persistable(self.store.recents), forKey: SettingsKey.recentCoverIDs)
            completion?()
        }
    }

    /// Stand-ins for failed downloads are never saved; only covers that really loaded.
    private static func persistable(_ covers: [Cover]) -> [String] {
        covers.map(\.id).filter { !$0.hasPrefix("fallback:") }
    }

    func stop() { cancellable = nil }

    // MARK: Restore

    private func resolve(_ ids: [String], completion: @escaping ([Cover]) -> Void) {
        var results = [Cover?](repeating: nil, count: ids.count)
        let group = DispatchGroup()
        for (position, id) in ids.enumerated() {
            if let cover = Self.builtInCover(forID: id) {
                results[position] = cover
            } else if let url = urlFromID(id) {
                group.enter()
                loader.load(url, allowNetwork: false) { image in
                    if let image { results[position] = Cover(id: id, image: image) }
                    group.leave()
                }
            } else if id.contains("|") {
                // A real track with no usable art: its cover was a deterministic built-in one.
                let image = BuiltInArtwork.cover(BuiltInArtwork.fallbackIndex(forKey: id))
                results[position] = Cover(id: id, image: image)
            }
        }
        group.notify(queue: .main) { completion(results.compactMap { $0 }) }
    }

    private func urlFromID(_ id: String) -> URL? {
        SpotifyParser.artworkURL(from: id) ?? AppleMusicArtwork.localURL(from: id)
    }

    static func builtInCover(forID id: String) -> Cover? {
        guard id.hasPrefix("builtin:"), let index = Int(id.dropFirst("builtin:".count)) else { return nil }
        return BuiltInArtwork.coverItem(index)
    }

    // MARK: Padding

    /// Built-in record ids to append so that `ids` (minus the current one) reaches `minimum`.
    static func paddingIDs(
        existing ids: [String], currentID: String?, minimum: Int = minimumCount, builtInCount: Int
    ) -> [String] {
        var present = Set(ids)
        if let currentID { present.insert(currentID) }
        let needed = minimum - ids.filter { $0 != currentID }.count
        guard needed > 0 else { return [] }
        var added: [String] = []
        for index in 0..<builtInCount where added.count < needed {
            let id = "builtin:\(index)"
            if present.insert(id).inserted { added.append(id) }
        }
        return added
    }

    static func padded(
        _ covers: [Cover], currentID: String?, minimum: Int = minimumCount
    ) -> [Cover] {
        var seen = Set<String>()
        var list = covers.filter { $0.id != currentID && seen.insert($0.id).inserted }
        let extra = paddingIDs(
            existing: list.map(\.id), currentID: currentID, minimum: minimum, builtInCount: BuiltInArtwork.count)
        list += extra.compactMap(builtInCover(forID:))
        return list
    }
}
