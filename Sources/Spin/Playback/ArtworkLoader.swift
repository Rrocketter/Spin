// PACKAGE: playback. Cover download, disk cache and decoding (spec 6.1). Main thread API.
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

final class ArtworkLoader {
    static let maxPixels = 1024
    static let maxFiles = 200

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.local.spin/artwork", isDirectory: true)
    }

    private let directory: URL
    private let session: URLSession
    private let memory = NSCache<NSString, CGImage>()
    private let queue = DispatchQueue(label: "spin.artwork", qos: .userInitiated, attributes: .concurrent)
    private var waiting: [String: [(CGImage?) -> Void]] = [:]

    init(directory: URL = ArtworkLoader.defaultDirectory, session: URLSession? = nil) {
        self.directory = directory
        memory.countLimit = 8
        memory.totalCostLimit = 16 * 1024 * 1024
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 10
            self.session = URLSession(configuration: configuration)
        }
    }

    /// SHA-256 of the URL string as lowercase hex.
    static func cacheFileName(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func cacheFileURL(for url: URL) -> URL {
        directory.appendingPathComponent(Self.cacheFileName(for: url))
    }

    /// Loads `url`: memory, then disk, then network (when `allowNetwork`).
    /// `completion` runs on the main thread, with nil on failure.
    func load(_ url: URL, allowNetwork: Bool = true, completion: @escaping (CGImage?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        let key = url.absoluteString
        if let image = memory.object(forKey: key as NSString) {
            completion(image)
            return
        }
        // An offline request must not answer a later request that may use the network.
        let waitKey = (allowNetwork ? "net|" : "off|") + key
        if waiting[waitKey] != nil {
            waiting[waitKey]?.append(completion)
            return
        }
        waiting[waitKey] = [completion]
        let file = cacheFileURL(for: url)
        queue.async { [weak self] in
            guard let self else { return }
            if let data = try? Data(contentsOf: file), let image = Self.decode(data) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                self.finish(key, waitKey, image)
            } else if allowNetwork {
                self.download(url, to: file, key: key, waitKey: waitKey)
            } else {
                self.finish(key, waitKey, nil)
            }
        }
    }

    private func download(_ url: URL, to file: URL, key: String, waitKey: String) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        session.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            guard ok, let data, let image = Self.decode(data) else {
                self.finish(key, waitKey, nil)
                return
            }
            try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            self.finish(key, waitKey, image)
        }.resume()
    }

    private func finish(_ key: String, _ waitKey: String, _ image: CGImage?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let image { self.memory.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height) }
            let callbacks = self.waiting.removeValue(forKey: waitKey) ?? []
            callbacks.forEach { $0(image) }
        }
    }

    /// Decodes with ImageIO, downsampled to at most `maxPixels`.
    static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Keeps the `limit` most recently used files, off the main thread.
    func prune(limit: Int = ArtworkLoader.maxFiles) {
        let directory = directory
        queue.async {
            let manager = FileManager.default
            let keys: [URLResourceKey] = [.contentModificationDateKey]
            guard let files = try? manager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
            else { return }
            guard files.count > limit else { return }
            let dated = files.map { file -> (URL, Date) in
                let date = (try? file.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
                return (file, date)
            }
            for (file, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(limit) {
                try? manager.removeItem(at: file)
            }
        }
    }
}

/// Decides which cover the store shows for a Spotify track (spec 6.2).
final class ArtworkController {
    private let store: NowPlayingStore
    private let loader: ArtworkLoader
    private var pendingKey: String?
    private var failedAt: [String: Date] = [:]
    static let retryInterval: TimeInterval = 30

    init(store: NowPlayingStore, loader: ArtworkLoader) {
        self.store = store
        self.loader = loader
    }

    /// Forget any load in flight (standalone took over).
    func cancel() { pendingKey = nil }

    func show(for track: Track?) {
        guard let track else {
            pendingKey = nil
            if store.artwork?.id != "builtin:0" { store.showArtwork(BuiltInArtwork.coverItem(0)) }
            return
        }
        let key = track.albumKey
        let shownID = store.artwork?.id
        if shownID == key {
            pendingKey = nil
            return
        }
        guard pendingKey != key else { return }
        // A failed download shows a stand-in under its own id, so a later track of the
        // same album can retry once the back-off has passed.
        if shownID == Self.fallbackID(for: key) {
            if track.artworkURL == nil { return }
            if let failed = failedAt[key], Date().timeIntervalSince(failed) < Self.retryInterval { return }
        }
        pendingKey = key
        // Never leave the store without a cover while the first one loads.
        if store.artwork == nil { store.showArtwork(BuiltInArtwork.coverItem(0)) }

        guard let url = track.artworkURL else {
            showFallback(key, failed: false)
            return
        }
        loader.load(url) { [weak self] image in
            guard let self, self.pendingKey == key else { return }
            self.pendingKey = nil
            if let image {
                self.failedAt[key] = nil
                self.store.showArtwork(Cover(id: key, image: image))
            } else {
                self.showFallback(key, failed: true)
            }
        }
    }

    static func fallbackID(for key: String) -> String { "fallback:" + key }

    private func showFallback(_ key: String, failed: Bool) {
        pendingKey = nil
        let image = BuiltInArtwork.cover(BuiltInArtwork.fallbackIndex(forKey: key))
        if failed {
            failedAt[key] = Date()
            store.showArtwork(Cover(id: Self.fallbackID(for: key), image: image))
        } else {
            store.showArtwork(Cover(id: key, image: image))
        }
    }
}
