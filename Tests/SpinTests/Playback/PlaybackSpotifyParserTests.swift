import Foundation
import XCTest

@testable import Spin

final class PlaybackSpotifyParserTests: XCTestCase {
    private func list(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let result = NSAppleEventDescriptor.list()
        for item in items { result.insert(item, at: 0) }  // 0 appends
        return result
    }

    private func full(
        state: Int32 = 1, position: Double = 12.5, durationMs: Int32 = 215_000, id: String = "spotify:track:abc",
        url: String = "https://i.scdn.co/image/xyz"
    ) -> NSAppleEventDescriptor {
        list([
            NSAppleEventDescriptor(int32: state), NSAppleEventDescriptor(double: position),
            NSAppleEventDescriptor(int32: durationMs), NSAppleEventDescriptor(string: id),
            NSAppleEventDescriptor(string: "Title"), NSAppleEventDescriptor(string: "Artist"),
            NSAppleEventDescriptor(string: "Album"), NSAppleEventDescriptor(string: url),
        ])
    }

    func testFullReadConvertsMillisecondsAndBuildsTrack() throws {
        let reading = try XCTUnwrap(SpotifyParser.parse(full()))
        XCTAssertEqual(reading.status, .playing)
        XCTAssertEqual(reading.position, 12.5, accuracy: 0.0001)
        let track = try XCTUnwrap(reading.track)
        XCTAssertEqual(track.duration, 215, accuracy: 0.0001)
        XCTAssertEqual(track.id, "spotify:track:abc")
        XCTAssertEqual([track.title, track.artist, track.album], ["Title", "Artist", "Album"])
        XCTAssertEqual(track.artworkURL?.absoluteString, "https://i.scdn.co/image/xyz")
    }

    func testPausedAndStoppedStates() {
        XCTAssertEqual(SpotifyParser.parse(full(state: 2))?.status, .paused)
        XCTAssertEqual(SpotifyParser.parse(full(state: 0))?.status, .stopped)
    }

    func testEmptyTrackMeansStoppedWithNoTrack() throws {
        let empty = list([
            NSAppleEventDescriptor(int32: 1), NSAppleEventDescriptor(double: 3),
            NSAppleEventDescriptor(int32: 0), NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: ""), NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(string: ""), NSAppleEventDescriptor(string: ""),
        ])
        let reading = try XCTUnwrap(SpotifyParser.parse(empty))
        XCTAssertNil(reading.track)
        XCTAssertEqual(reading.status, .stopped)
        let snapshot = SpotifyParser.snapshot(from: reading, track: reading.track, sampledAt: Date())
        XCTAssertEqual(snapshot.source, .spotify)
        XCTAssertEqual(snapshot.status, .stopped)
    }

    func testLightReadWithAndWithoutTrack() throws {
        let light = list([
            NSAppleEventDescriptor(int32: 1), NSAppleEventDescriptor(double: 7.25),
            NSAppleEventDescriptor(string: "spotify:track:q"),
        ])
        let reading = try XCTUnwrap(SpotifyParser.parse(light))
        XCTAssertEqual(reading.trackID, "spotify:track:q")
        XCTAssertNil(reading.track)
        XCTAssertEqual(reading.position, 7.25, accuracy: 0.0001)

        let none = list([
            NSAppleEventDescriptor(int32: 2), NSAppleEventDescriptor(double: 0),
            NSAppleEventDescriptor(string: ""),
        ])
        XCTAssertEqual(SpotifyParser.parse(none)?.status, .stopped)
    }

    func testNonHTTPArtworkIsDropped() {
        XCTAssertNil(SpotifyParser.parse(full(url: ""))?.track?.artworkURL)
        XCTAssertNil(SpotifyParser.parse(full(url: "file:///tmp/a.png"))?.track?.artworkURL)
        XCTAssertNotNil(SpotifyParser.parse(full(url: "http://example.com/a.jpg"))?.track?.artworkURL)
    }

    func testWrongShapeIsRejected() {
        XCTAssertNil(SpotifyParser.parse(list([NSAppleEventDescriptor(int32: 1)])))
    }

    /// Compiles only; nothing is sent to Spotify.
    func testControlScriptsCompile() throws {
        for script in SpotifyScript.allCases where !SpotifyAppleScriptRunner.compiles(script) {
            throw XCTSkip("Spotify scripting dictionary not available: \(script)")
        }
    }
}
