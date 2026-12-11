// Apple Music covers: pseudo URLs, iTunes Search lookup, provider (spec 6.4).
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

    /// `spin-cover://applemusic/<sha256 of "artist|album", lowercased>`. A track with no album
    /// (single, stream, loose file) is keyed by its title too, so one artist's albumless
    /// tracks do not share a cover. nil when there is nothing to key on.
    static func coverURL(artist: String, album: String, title: String = "") -> URL? {
        var key = "\(artist)|\(album)"
        if album.isEmpty, !title.isEmpty { key += "|\(title)" }
        key = key.lowercased()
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

    /// `https://itunes.apple.com/search?term=<artist album>&entity=album&limit=5&country=<region>`.
    /// A track with no album searches songs by artist and title instead.
    static func searchURL(
        artist: String, album: String, title: String = "",
        country: String? = Locale.current.region?.identifier
    ) -> URL? {
        let byTitle = album.isEmpty && !title.isEmpty
        let term = [artist, byTitle ? title : album].filter { !$0.isEmpty }.joined(separator: " ")
        guard !term.isEmpty else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var string = "https://itunes.apple.com/search?term=\(encoded)&entity=\(byTitle ? "song" : "album")&limit=5"
        if let country, country.count == 2, country.allSatisfy({ $0.isLetter && $0.isASCII }) {
            string += "&country=\(country.uppercased())"
        }
        return URL(string: string)
    }

    /// Lowercase, no accents, letters and digits only; drops a trailing "(Deluxe Edition)",
    /// "[Remastered]" or " - Single" so editions of one album compare equal.
    static func normalized(_ text: String) -> String {
        var value = text
        for pattern in [#"\s*[\(\[][^\)\]]*[\)\]]\s*$"#, #"\s+-\s+(single|ep)\s*$"#] {
            if let range = value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                value.removeSubrange(range)
            }
        }
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func matchScore(_ candidate: String?, _ wanted: String) -> Int? {
        let a = normalized(candidate ?? ""), b = normalized(wanted)
        guard !a.isEmpty, !b.isEmpty else { return nil }
        if a == b { return 2 }
        return a.contains(b) || b.contains(a) ? 1 : nil
    }

    /// Picks the best result for the track and swaps its artwork size for 1000x1000bb.
    /// With an album (or a title) to match, a result must match it and the artist, or nothing
    /// is returned. With neither, the first result is used.
    static func artworkURL(fromSearch data: Data, artist: String = "", album: String = "", title: String = "") -> URL? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let results = object["results"] as? [[String: Any]]
        else { return nil }
        let byTitle = album.isEmpty && !title.isEmpty
        let wanted = byTitle ? title : album
        var best: (score: Int, art: String)?
        for result in results {
            guard let small = result["artworkUrl100"] as? String else { continue }
            var score = 0
            if !wanted.isEmpty {
                guard let name = matchScore(byTitle ? result["trackName"] as? String : result["collectionName"] as? String, wanted)
                else { continue }
                score += name
            }
            if !artist.isEmpty {
                let resultArtist = result["artistName"] as? String
                if let artistScore = matchScore(resultArtist, artist) {
                    score += artistScore
                } else if normalized(resultArtist ?? "") == "variousartists", !byTitle {
                    score += 0
                } else {
                    continue
                }
            }
            if best == nil || score > best!.score { best = (score, small) }
        }
        return best.flatMap { upscaled($0.art) }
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
            self?.searchOnline(artist: track.artist, album: track.album, title: track.title, completion: completion)
        }
    }

    private func searchOnline(artist: String, album: String, title: String, completion: @escaping (Data?) -> Void) {
        let finish: (Data?) -> Void = { data in DispatchQueue.main.async { completion(data) } }
        guard let url = AppleMusicArtwork.searchURL(artist: artist, album: album, title: title) else {
            finish(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self, Self.isOK(response), let data,
                let imageURL = AppleMusicArtwork.artworkURL(fromSearch: data, artist: artist, album: album, title: title)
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
