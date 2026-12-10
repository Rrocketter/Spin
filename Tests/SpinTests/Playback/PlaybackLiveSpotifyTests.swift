import Foundation
import XCTest

@testable import Spin

/// Opt-in checks against a running Spotify: `SPIN_LIVE_SPOTIFY=1 swift test --filter PlaybackLive`.
/// Reads only. `SPIN_LIVE_PLAYPAUSE=1` also sends playpause twice within a second (net state unchanged).
final class PlaybackLiveSpotifyTests: XCTestCase {
    private var enabled: Bool { ProcessInfo.processInfo.environment["SPIN_LIVE_SPOTIFY"] == "1" }

    func testLiveReadAndTimings() throws {
        try XCTSkipUnless(enabled && SpotifyRunning.isRunning(), "live Spotify checks are opt-in")
        let store = NowPlayingStore()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("spin-live-\(UUID().uuidString)")
        let name = "spin.playback.live.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let coordinator = PlaybackCoordinator(
            store: store, runner: SpotifyAppleScriptRunner(), isRunning: SpotifyRunning.isRunning,
            artworkDirectory: directory, defaults: defaults)
        store.commandHandler = coordinator
        coordinator.start()
        defer {
            coordinator.stop()
            try? FileManager.default.removeItem(at: directory)
        }
        let snapshot = store.snapshot
        print("[live] source=\(snapshot.source) status=\(snapshot.status) pos=\(snapshot.position)")
        print("[live] track=\(String(describing: snapshot.track))")
        XCTAssertEqual(snapshot.source, .spotify)

        // Let the cover arrive through the run loop.
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline, store.artwork?.id != snapshot.track?.albumKey {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        print("[live] artwork id=\(store.artwork?.id ?? "nil") expected=\(snapshot.track?.albumKey ?? "nil")")
        if snapshot.track != nil { XCTAssertEqual(store.artwork?.id, snapshot.track?.albumKey) }

        // Light-poll timing: 40 direct polls through a bridge sharing the real runner.
        let bridge = SpotifyBridge(store: NowPlayingStore(), isRunning: SpotifyRunning.isRunning)
        bridge.start()  // first poll is a full read (also compiles scripts)
        for _ in 0..<40 { bridge.pollNow() }
        bridge.stop()
        let median = try XCTUnwrap(bridge.medianLightPollMilliseconds)
        let worst = bridge.lightPollMilliseconds.max() ?? 0
        print("[live] light poll median=\(median) ms max=\(worst) ms over \(bridge.lightPollMilliseconds.count)")
        XCTAssertLessThan(median, 40)

        if ProcessInfo.processInfo.environment["SPIN_LIVE_PLAYPAUSE"] == "1" {
            let before = store.snapshot.status
            store.perform(.playPause)
            store.perform(.playPause)
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            print("[live] playpause x2: before=\(before) after=\(store.snapshot.status)")
            // Not asserted: Spotify can drop the second of two rapid playpause events.
        }
    }
}
