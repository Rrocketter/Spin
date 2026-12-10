import Foundation
import XCTest

@testable import Spin

final class PlaybackStandalonePlayerTests: XCTestCase {
    private var time = Date(timeIntervalSince1970: 1_000)
    private var published: [PlaybackSnapshot] = []
    private var shown: [Int] = []

    private func makePlayer() -> StandalonePlayer {
        StandalonePlayer(
            recordCount: 3,
            trackProvider: { Track(id: "builtin:\($0)", title: "T\($0)", artist: "A", album: "B", duration: 100, artworkURL: nil) },
            now: { [unowned self] in self.time },
            runsTimer: false,
            publish: { [unowned self] in self.published.append($0) },
            showRecord: { [unowned self] in self.shown.append($0) })
    }

    func testStartsPlayingOnRecordZero() {
        let player = makePlayer()
        XCTAssertTrue(player.isFrozen)
        player.resume()
        XCTAssertEqual(shown, [0])
        XCTAssertEqual(published.last?.status, .playing)
        XCTAssertEqual(published.last?.source, .standalone)
        XCTAssertEqual(published.last?.track?.id, "builtin:0")
        time.addTimeInterval(10)
        XCTAssertEqual(player.currentPosition(), 10, accuracy: 0.001)
    }

    func testPlayPauseKeepsPosition() {
        let player = makePlayer()
        player.resume()
        time.addTimeInterval(5)
        player.perform(.playPause)
        XCTAssertEqual(published.last?.status, .paused)
        time.addTimeInterval(20)
        XCTAssertEqual(player.currentPosition(), 5, accuracy: 0.001)
        player.perform(.playPause)
        time.addTimeInterval(2)
        XCTAssertEqual(player.currentPosition(), 7, accuracy: 0.001)
    }

    func testNextWraps() {
        let player = makePlayer()
        player.resume()
        for _ in 0..<3 { player.perform(.next) }
        XCTAssertEqual(player.index, 0)
        XCTAssertEqual(shown, [0, 1, 2, 0])
    }

    func testPreviousRestartsAfterThreeSecondsAndGoesBackBefore() {
        let player = makePlayer()
        player.resume()
        player.perform(.next)  // record 1
        time.addTimeInterval(10)
        player.perform(.previous)
        XCTAssertEqual(player.index, 1)
        XCTAssertEqual(player.currentPosition(), 0, accuracy: 0.001)
        time.addTimeInterval(2)
        player.perform(.previous)
        XCTAssertEqual(player.index, 0)
        player.perform(.previous)  // within 3 s of record 0 wraps to the last
        XCTAssertEqual(player.index, 2)
    }

    func testAdvancesAtEndOfRecord() {
        let player = makePlayer()
        player.resume()
        time.addTimeInterval(99)
        player.tick()
        XCTAssertEqual(player.index, 0)
        time.addTimeInterval(2)
        player.tick()
        XCTAssertEqual(player.index, 1)
        XCTAssertEqual(published.last?.track?.id, "builtin:1")
    }

    func testFreezeKeepsPositionAndIgnoresInput() {
        let player = makePlayer()
        player.resume()
        time.addTimeInterval(30)
        player.freeze()
        let count = published.count
        time.addTimeInterval(500)
        player.perform(.next)
        player.tick()
        XCTAssertEqual(published.count, count)
        XCTAssertEqual(player.index, 0)
        player.resume()
        XCTAssertEqual(player.currentPosition(), 30, accuracy: 0.001)
        XCTAssertEqual(published.last?.status, .playing)
    }
}
