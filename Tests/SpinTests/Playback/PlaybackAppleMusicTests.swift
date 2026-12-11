import CoreGraphics
import Foundation
import ImageIO
import XCTest

@testable import Spin

/// Scripted runner that records every script it is asked to run.
private final class MusicFakeRunner: SpotifyScriptRunning {
    var results: [SpotifyScript: Result<NSAppleEventDescriptor, SpotifyScriptError>] = [:]
    private(set) var ran: [SpotifyScript] = []
    func run(_ script: SpotifyScript) -> Result<NSAppleEventDescriptor, SpotifyScriptError> {
        ran.append(script)
        return results[script] ?? .failure(SpotifyScriptError(code: -1, message: "unset"))
    }
}

private func readList(state: Int32, position: Double, id: String, title: String = "T",
    artist: String = "A", album: String = "B") -> NSAppleEventDescriptor {
    let list = NSAppleEventDescriptor.list()
    let items: [NSAppleEventDescriptor] = [
        NSAppleEventDescriptor(int32: state), NSAppleEventDescriptor(double: position),
        NSAppleEventDescriptor(int32: 200_000), NSAppleEventDescriptor(string: id),
        NSAppleEventDescriptor(string: title), NSAppleEventDescriptor(string: artist),
        NSAppleEventDescriptor(string: album), NSAppleEventDescriptor(string: ""),
    ]
    for item in items { list.insert(item, at: 0) }
    return list
}

private func pngData() -> Data {
    let context = CGContext(
        data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    let output = NSMutableData()
    let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return output as Data
}

final class SourceSelectorTests: XCTestCase {
    private let early = Date(timeIntervalSince1970: 100)
    private let late = Date(timeIntervalSince1970: 200)

    private func playing(_ since: Date) -> SourceCandidate {
        SourceCandidate(status: .playing, hasTrack: true, playingSince: since)
    }
    private let paused = SourceCandidate(status: .paused, hasTrack: true, playingSince: nil)
    private let stopped = SourceCandidate(status: .stopped, hasTrack: false, playingSince: nil)

    private func auto(_ s: SourceCandidate?, _ m: SourceCandidate?, last: PlayerApp? = nil) -> PlayerApp? {
        SourceSelector.choose(setting: .auto, spotify: s, appleMusic: m, lastActive: last)
    }

    func testAutoPicksThePlayingApp() {
        XCTAssertEqual(auto(paused, playing(early)), .appleMusic)
        XCTAssertEqual(auto(playing(early), paused), .spotify)
        XCTAssertEqual(auto(playing(early), nil), .spotify)
        XCTAssertEqual(auto(nil, playing(early)), .appleMusic)
    }

    func testAutoBothPlayingPicksMostRecentStart() {
        XCTAssertEqual(auto(playing(early), playing(late)), .appleMusic)
        XCTAssertEqual(auto(playing(late), playing(early)), .spotify)
    }

    func testAutoBothPlayingTieKeepsLastActiveThenSpotify() {
        XCTAssertEqual(auto(playing(early), playing(early), last: .appleMusic), .appleMusic)
        XCTAssertEqual(auto(playing(early), playing(early), last: .spotify), .spotify)
        XCTAssertEqual(auto(playing(early), playing(early)), .spotify)
    }

    func testAutoNeitherPlayingKeepsLastActive() {
        XCTAssertEqual(auto(paused, paused, last: .appleMusic), .appleMusic)
        XCTAssertEqual(auto(paused, paused, last: .spotify), .spotify)
        XCTAssertEqual(auto(paused, stopped, last: .appleMusic), .appleMusic)
    }

    func testAutoNeitherPlayingWithoutHistoryPrefersPausedWithTrack() {
        XCTAssertEqual(auto(stopped, paused), .appleMusic)
        XCTAssertEqual(auto(paused, stopped), .spotify)
        XCTAssertEqual(auto(stopped, stopped), .spotify)
        XCTAssertEqual(auto(nil, stopped), .appleMusic)
    }

    func testAutoLastActiveGoneFallsToTheOtherRunningApp() {
        XCTAssertEqual(auto(paused, nil, last: .appleMusic), .spotify)
    }

    func testAutoNothingRunningIsStandalone() {
        XCTAssertNil(auto(nil, nil))
        XCTAssertNil(auto(nil, nil, last: .spotify))
    }

    func testForcedSettingsIgnoreTheOtherApp() {
        XCTAssertEqual(
            SourceSelector.choose(setting: .spotify, spotify: paused, appleMusic: playing(late), lastActive: nil),
            .spotify)
        XCTAssertEqual(
            SourceSelector.choose(setting: .appleMusic, spotify: playing(late), appleMusic: paused, lastActive: nil),
            .appleMusic)
        XCTAssertNil(SourceSelector.choose(setting: .spotify, spotify: nil, appleMusic: playing(late), lastActive: nil))
        XCTAssertNil(SourceSelector.choose(setting: .appleMusic, spotify: playing(late), appleMusic: nil, lastActive: nil))
    }
}

final class AppleMusicArtworkTests: XCTestCase {
    func testCoverURLIsStableAndCaseInsensitive() {
        let a = AppleMusicArtwork.coverURL(artist: "Daft Punk", album: "Discovery")
        XCTAssertEqual(a, AppleMusicArtwork.coverURL(artist: "daft punk", album: "DISCOVERY"))
        XCTAssertNotEqual(a, AppleMusicArtwork.coverURL(artist: "Daft Punk", album: "Homework"))
        XCTAssertTrue(AppleMusicArtwork.isLocalCover(a!))
        XCTAssertEqual(AppleMusicArtwork.localURL(from: a!.absoluteString), a)
        XCTAssertNil(AppleMusicArtwork.coverURL(artist: "", album: ""))
        // Albumless tracks get their own key per title.
        XCTAssertNotEqual(
            AppleMusicArtwork.coverURL(artist: "Daft Punk", album: "", title: "One More Time"),
            AppleMusicArtwork.coverURL(artist: "Daft Punk", album: "", title: "Aerodynamic"))
        XCTAssertNil(AppleMusicArtwork.localURL(from: "https://example.com/a.jpg"))
    }

    func testSearchURLEncodesTheTerm() {
        let url = AppleMusicArtwork.searchURL(artist: "Simon & Garfunkel", album: "Bridge Over Troubled Water", country: "US")
        XCTAssertEqual(
            url?.absoluteString,
            "https://itunes.apple.com/search?term=Simon%20%26%20Garfunkel%20Bridge%20Over%20Troubled%20Water&entity=album&limit=5&country=US")
        let single = AppleMusicArtwork.searchURL(artist: "Daft Punk", album: "", title: "Aerodynamic", country: nil)
        XCTAssertEqual(single?.absoluteString, "https://itunes.apple.com/search?term=Daft%20Punk%20Aerodynamic&entity=song&limit=5")
        XCTAssertNil(AppleMusicArtwork.searchURL(artist: "", album: ""))
        XCTAssertNotNil(AppleMusicArtwork.searchURL(artist: "", album: "Only Album"))
    }

    func testSearchResultMatchingPicksTheRightAlbum() {
        let json = """
            {"results":[
            {"artistName":"Other Band","collectionName":"Discovery","artworkUrl100":"https://x.example/wrong/100x100bb.jpg"},
            {"artistName":"Daft Punk","collectionName":"Discovery (Deluxe Edition)","artworkUrl100":"https://x.example/right/100x100bb.jpg"}]}
            """
        XCTAssertEqual(
            AppleMusicArtwork.artworkURL(fromSearch: Data(json.utf8), artist: "Daft Punk", album: "Discovery")?.absoluteString,
            "https://x.example/right/1000x1000bb.jpg")
        XCTAssertNil(AppleMusicArtwork.artworkURL(fromSearch: Data(json.utf8), artist: "Daft Punk", album: "Homework"))
        let various = """
            {"results":[{"artistName":"Various Artists","collectionName":"Now 50","artworkUrl100":"https://x.example/v/100x100bb.jpg"}]}
            """
        XCTAssertNotNil(AppleMusicArtwork.artworkURL(fromSearch: Data(various.utf8), artist: "Some Band", album: "Now 50"))
    }

    func testSearchResultParsingSwapsTheSize() {
        let json = """
            {"resultCount":1,"results":[{"artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/Music/x/100x100bb.jpg"}]}
            """
        XCTAssertEqual(
            AppleMusicArtwork.artworkURL(fromSearch: Data(json.utf8))?.absoluteString,
            "https://is1-ssl.mzstatic.com/image/thumb/Music/x/1000x1000bb.jpg")
        XCTAssertNil(AppleMusicArtwork.artworkURL(fromSearch: Data(#"{"resultCount":0,"results":[]}"#.utf8)))
        XCTAssertNil(AppleMusicArtwork.artworkURL(fromSearch: Data("not json".utf8)))
        XCTAssertNil(AppleMusicArtwork.upscaled("http://insecure.example.com/100x100bb.jpg"))
    }

    func testLooksLikeImage() {
        XCTAssertTrue(AppleMusicArtwork.looksLikeImage(pngData()))
        XCTAssertFalse(AppleMusicArtwork.looksLikeImage(Data()))
        XCTAssertFalse(AppleMusicArtwork.looksLikeImage(Data("hello".utf8)))
    }

    /// Compiles only; nothing is sent to Music.
    func testMusicScriptsCompile() throws {
        for script in SpotifyScript.allCases where !SpotifyAppleScriptRunner.compiles(script, app: .appleMusic) {
            throw XCTSkip("Music scripting dictionary not available: \(script)")
        }
    }

    func testMusicScriptsAddressMusicOnly() {
        for script in SpotifyScript.allCases {
            let text = script.source(for: .appleMusic)
            XCTAssertFalse(text.contains("spotify"), "\(script)")
        }
        XCTAssertTrue(SpotifyScript.full.source(for: .appleMusic).contains("com.apple.Music"))
    }

    func testPlayerAppConstants() {
        XCTAssertEqual(PlayerApp.appleMusic.bundleID, "com.apple.Music")
        XCTAssertEqual(PlayerApp.appleMusic.changeNotification.rawValue, "com.apple.Music.playerInfo")
        XCTAssertEqual(PlayerApp.appleMusic.playbackSource, .appleMusic)
    }
}

final class AppleMusicBridgeTests: XCTestCase {
    func testNotRunningSendsNoScript() {
        let runner = MusicFakeRunner()
        let bridge = SpotifyBridge(store: NowPlayingStore(), app: .appleMusic, runner: runner, isRunning: { false })
        bridge.start()
        XCTAssertFalse(bridge.send(.playPause))
        var data: Data? = Data([1])
        bridge.readEmbeddedArtwork(trackID: "x") { data = $0 }
        bridge.stop()
        XCTAssertNil(data)
        XCTAssertEqual(runner.ran, [])
        XCTAssertTrue(bridge.hasReported)
        XCTAssertFalse(bridge.isActive)
    }

    func testRunningPublishesAppleMusicSnapshotWithCoverURL() {
        let runner = MusicFakeRunner()
        runner.results[.full] = .success(readList(state: 1, position: 12, id: "PID1", artist: "Daft Punk", album: "Discovery"))
        let store = NowPlayingStore()
        let bridge = SpotifyBridge(store: store, app: .appleMusic, runner: runner, isRunning: { true })
        bridge.start()
        bridge.stop()
        XCTAssertEqual(store.snapshot.source, .appleMusic)
        XCTAssertEqual(store.snapshot.track?.id, "PID1")
        XCTAssertEqual(store.snapshot.track?.duration, 200)
        XCTAssertEqual(
            store.snapshot.track?.artworkURL, AppleMusicArtwork.coverURL(artist: "Daft Punk", album: "Discovery"))
        XCTAssertNotNil(bridge.playingSince)
    }

    func testNonPublishingBridgeKeepsStateAndDeliversOnSwitch() {
        let runner = MusicFakeRunner()
        runner.results[.full] = .success(readList(state: 2, position: 5, id: "PID1"))
        let store = NowPlayingStore()
        let bridge = SpotifyBridge(store: store, app: .appleMusic, runner: runner, isRunning: { true })
        bridge.setPublishing(false)
        var tracks: [Track?] = []
        bridge.onTrackChanged = { tracks.append($0) }
        bridge.start()
        bridge.stop()
        XCTAssertEqual(store.snapshot.source, .standalone)
        XCTAssertEqual(tracks.count, 0)
        XCTAssertEqual(bridge.latestSnapshot?.status, .paused)
        XCTAssertNil(bridge.playingSince)
        bridge.setPublishing(true)
        XCTAssertEqual(store.snapshot.source, .appleMusic)
        XCTAssertEqual(tracks.count, 1)
    }

    func testEmbeddedArtworkReadReturnsBytesAndIgnoresStaleTrack() {
        let runner = MusicFakeRunner()
        runner.results[.full] = .success(readList(state: 1, position: 1, id: "PID1"))
        runner.results[.artwork] = .success(NSAppleEventDescriptor(descriptorType: DescType(typeData), data: pngData())!)
        let bridge = SpotifyBridge(store: NowPlayingStore(), app: .appleMusic, runner: runner, isRunning: { true })
        bridge.start()
        var got: Data?
        bridge.readEmbeddedArtwork(trackID: "PID1") { got = $0 }
        XCTAssertNotNil(got)
        var stale: Data? = Data([1])
        bridge.readEmbeddedArtwork(trackID: "OTHER") { stale = $0 }
        bridge.stop()
        XCTAssertNil(stale)
        // An empty text result (no artwork) is not data.
        runner.results[.artwork] = .success(NSAppleEventDescriptor(string: ""))
        var none: Data? = Data([1])
        let again = SpotifyBridge(store: NowPlayingStore(), app: .appleMusic, runner: runner, isRunning: { true })
        again.start()
        again.readEmbeddedArtwork(trackID: "PID1") { none = $0 }
        again.stop()
        XCTAssertNil(none)
    }
}

final class AppleMusicCoordinatorTests: XCTestCase {
    private struct Rig {
        let coordinator: PlaybackCoordinator
        let store: NowPlayingStore
        let spotify: MusicFakeRunner
        let music: MusicFakeRunner
    }

    private func rig(
        spotify spotifyState: (Int32, String)?, music musicState: (Int32, String)?,
        setting: MusicSourceSetting = .auto
    ) -> Rig {
        let spotify = MusicFakeRunner()
        let music = MusicFakeRunner()
        if let s = spotifyState { spotify.results[.full] = .success(readList(state: s.0, position: 1, id: s.1)) }
        if let m = musicState { music.results[.full] = .success(readList(state: m.0, position: 2, id: m.1)) }
        let store = NowPlayingStore()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("spin-am-\(UUID().uuidString)")
        let name = "spin.playback.am.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let coordinator = PlaybackCoordinator(
            store: store, runner: spotify, isRunning: { spotifyState != nil },
            musicRunner: music, musicIsRunning: { musicState != nil },
            sourceSetting: setting, artworkDirectory: directory, defaults: defaults)
        store.commandHandler = coordinator
        return Rig(coordinator: coordinator, store: store, spotify: spotify, music: music)
    }

    func testAutoPicksTheApplePlayingApp() {
        let r = rig(spotify: (2, "spotify:track:1"), music: (1, "PID"))
        r.coordinator.start()
        defer { r.coordinator.stop() }
        XCTAssertEqual(r.store.snapshot.source, .appleMusic)
        XCTAssertEqual(r.coordinator.activeApp, .appleMusic)
        XCTAssertEqual(r.store.snapshot.track?.id, "PID")
    }

    func testAutoOnlySpotifyRunning() {
        let r = rig(spotify: (1, "spotify:track:1"), music: nil)
        r.coordinator.start()
        defer { r.coordinator.stop() }
        XCTAssertEqual(r.store.snapshot.source, .spotify)
        XCTAssertEqual(r.music.ran, [])
    }

    func testNeitherRunningIsStandaloneAndSendsNoScripts() {
        let r = rig(spotify: nil, music: nil)
        r.coordinator.start()
        XCTAssertEqual(r.store.snapshot.source, .standalone)
        r.store.perform(.next)
        XCTAssertEqual(r.store.snapshot.track?.id, "builtin:1")
        r.coordinator.stop()
        XCTAssertEqual(r.spotify.ran, [])
        XCTAssertEqual(r.music.ran, [])
    }

    func testControlsGoToTheActiveSource() {
        let r = rig(spotify: (2, "spotify:track:1"), music: (1, "PID"))
        r.coordinator.start()
        defer { r.coordinator.stop() }
        r.store.perform(.playPause)
        r.store.perform(.next)
        r.store.perform(.previous)
        XCTAssertEqual(r.music.ran.filter { [.playPause, .next, .previous].contains($0) }, [.playPause, .next, .previous])
        XCTAssertFalse(r.spotify.ran.contains(.playPause))
    }

    func testForcedSpotifyNeverPollsMusic() {
        let r = rig(spotify: (2, "spotify:track:1"), music: (1, "PID"), setting: .spotify)
        r.coordinator.start()
        defer { r.coordinator.stop() }
        XCTAssertEqual(r.store.snapshot.source, .spotify)
        XCTAssertEqual(r.music.ran, [])
    }

    func testForcedAppleMusicWithMusicClosedIsStandalone() {
        let r = rig(spotify: (1, "spotify:track:1"), music: nil, setting: .appleMusic)
        r.coordinator.start()
        defer { r.coordinator.stop() }
        XCTAssertEqual(r.store.snapshot.source, .standalone)
        XCTAssertEqual(r.spotify.ran, [])
    }

    func testSwitchingTheSettingMovesTheSource() {
        let r = rig(spotify: (1, "spotify:track:1"), music: (2, "PID"), setting: .auto)
        r.coordinator.start()
        defer { r.coordinator.stop() }
        XCTAssertEqual(r.store.snapshot.source, .spotify)
        r.coordinator.setSourceSetting(.appleMusic)
        XCTAssertEqual(r.store.snapshot.source, .appleMusic)
        XCTAssertEqual(r.store.snapshot.status, .paused)
        r.coordinator.setSourceSetting(.spotify)
        XCTAssertEqual(r.store.snapshot.source, .spotify)
    }

    func testMusicArtworkFromEmbeddedBytesIsShownAndCached() {
        let r = rig(spotify: nil, music: (1, "PID"))
        r.music.results[.full] = .success(readList(state: 1, position: 2, id: "PID", artist: "Daft Punk", album: "Discovery"))
        r.music.results[.artwork] = .success(NSAppleEventDescriptor(descriptorType: DescType(typeData), data: pngData())!)
        r.coordinator.start()
        defer { r.coordinator.stop() }
        let expected = AppleMusicArtwork.coverURL(artist: "Daft Punk", album: "Discovery")!.absoluteString
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline, r.store.artwork?.id != expected {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertEqual(r.store.artwork?.id, expected)
    }
}
