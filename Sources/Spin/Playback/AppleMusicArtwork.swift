// PACKAGE: playback. Apple Music covers: pseudo URLs, iTunes Search lookup, provider (spec 6.4).
import CryptoKit
import Foundation
import ImageIO

/// Supplies cover bytes for tracks that have no remote artwork URL.
protocol LocalArtworkProviding: AnyObject {
    /// Raw image bytes (any ImageIO format), or nil. `completion` runs on the main thread.
    func fetchCover(for track: Track, completion: @escaping (Data?) -> Void)
}

/// Pure helpers. A Music track has no artwork URL, so its cover gets a stable pseudo URL
/// keyed by artist and album. `ArtworkLoader` then caches it on disk like any other cover,
/// and the recents stack can restore it by that id.
enum AppleMusicArtwork {
    static let scheme = "spin-cover"
    static let coverSize = 1000

    /// `spin-cover://applemusic/<sha256 of "artist|album", lowercased>`. nil when both are empty.
    static func coverURL(artist: String, album: String) -> URL? {
        let key = "\(artist)|\(album)".lowercased()
        guard key != "|" else { return nil }
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL(string: "\(scheme)://applemusic/\(digest)")
    }

    static func isLocalCover(_ url: URL) -> Bool { url.scheme == scheme }

    /// A saved recents id that is a pseudo cover URL.
    static func localURL(from id: String) -> URL? {
        guard let url = URL(string: id), isLocalCover(url) else { return nil }
        return url
    }

    /// `https://itunes.apple.com/search?term=<artist album>&entity=album&limit=1`
    static func searchURL(artist: String, album: String) -> URL? {
        let term = [artist, album].filter { !$0.isEmpty }.joined(separator: " ")
        guard !term.isEmpty else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=album&limit=1")
    }

    /// Reads `results[0].artworkUrl100` and swaps its size for 1000x1000bb.
    static func artworkURL(fromSearch data: Data) -> URL? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let results = object["results"] as? [[String: Any]],
            let first = results.first,
            let small = first["artworkUrl100"] as? String
        else { return nil }
        return upscaled(small)
    }

    static func upscaled(_ string: String) -> URL? {
        let large = string.replacingOccurrences(of: "100x100bb", with: "\(coverSize)x\(coverSize)bb")
        guard let url = URL(string: large), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    /// Cheap check that `data` is an image ImageIO can open (no full decode).
    static func looksLikeImage(_ data: Data) -> Bool {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }
}

/// Embedded cover first, then the free iTunes Search API. Network work is one search and
/// one image download per album; the controller caches the result by artist and album.
final class AppleMusicArtworkProvider: LocalArtworkProviding {
    typealias EmbeddedReader = (_ trackID: String, _ completion: @escaping (Data?) -> Void) -> Void

    private let embedded: EmbeddedReader
    private let session: URLSession

    init(session: URLSession? = nil, embedded: @escaping EmbeddedReader) {
        self.embedded = embedded
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 15
            self.session = URLSession(configuration: configuration)
        }
    }

    func fetchCover(for track: Track, completion: @escaping (Data?) -> Void) {
        embedded(track.id) { [weak self] data in
            if let data, AppleMusicArtwork.looksLikeImage(data) {
                completion(data)
                return
            }
            self?.searchOnline(artist: track.artist, album: track.album, completion: completion)
        }
    }

    private func searchOnline(artist: String, album: String, completion: @escaping (Data?) -> Void) {
        let finish: (Data?) -> Void = { data in DispatchQueue.main.async { completion(data) } }
        guard let url = AppleMusicArtwork.searchURL(artist: artist, album: album) else {
            finish(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self, Self.isOK(response), let data,
                let imageURL = AppleMusicArtwork.artworkURL(fromSearch: data)
            else {
                finish(nil)
                return
            }
            self.session.dataTask(with: imageURL) { image, response, _ in
                finish(Self.isOK(response) ? image : nil)
            }.resume()
        }.resume()
    }

    private static func isOK(_ response: URLResponse?) -> Bool {
        (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
    }
}
