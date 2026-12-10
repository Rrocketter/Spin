import Foundation
import XCTest

@testable import Spin

/// Scripted runner: records every script it is asked to run.
private final class PlaybackFakeRunner: SpotifyScriptRunning {
    var results: [SpotifyScript: Result<NSAppleEventDescriptor, SpotifyScriptError>] = [:]
    private(set) var ran: [SpotifyScript] = []
    func run(_ script: SpotifyScript) -> Result<NSAppleEventDescriptor, SpotifyScriptError> {
        ran.append(script)
        return results[script] ?? .failure(SpotifyScriptError(code: -1, message: "unset"))
    }
}

final class PlaybackBridgeTests: XCTestCase {
    private func fullList(id: String = "spotify:track:1") -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        let items: [NSAppleEventDescriptor] = [
            NSAppleEventDescriptor(int32: 1), NSAppleEventDescriptor(double: 42),
            NSAppleEventDescriptor(int32: 200_000), NSAppleEventDescriptor(string: id),
            NSAppleEventDescriptor(string: "T"), NSAppleEventDescriptor(string: "A"),
            NSAppleEventDescriptor(string: "B"), NSAppleEventDescriptor(string: ""),
        ]
        for item in items { list.insert(item, at: 0) }
        return list
    }

    func testNotRunningSendsNoScriptAndSelectsStandalone() {
        let runner = PlaybackFakeRunner()
        let store = NowPlayingStore()
        let bridge = SpotifyBridge(store: store, runner: runner, isRunning: { false })
        var active: [Bool] = []
        bridge.onActiveChanged = { active.append($0) }
        bridge.start()
        bridge.stop()
        XCTAssertEqual(runner.ran, [])
        XCTAssertEqual(active, [false])
        XCTAssertFalse(bridge.send(.playPause))
        XCTAssertEqual(runner.ran, [])
    }

    func testRunningPublishesSpotifySnapshot() {
        let runner = PlaybackFakeRunner()
        runner.results[.full] = .success(fullList())
        let store = NowPlayingStore()
        let bridge = SpotifyBridge(store: store, runner: runner, isRunning: { true })
        var tracks: [Track?] = []
        bridge.onTrackChanged = { tracks.append($0) }
        bridge.start()
        bridge.stop()
        XCTAssertEqual(store.snapshot.source, .spotify)
        XCTAssertEqual(store.snapshot.track?.duration, 200)
        XCTAssertEqual(store.snapshot.position, 42)
        XCTAssertEqual(tracks.count, 1)
    }

    func testPermissionDeniedFallsBackAndSetsFlag() {
        let runner = PlaybackFakeRunner()
        runner.results[.full] = .failure(SpotifyScriptError(code: -1743, message: ""))
        let store = NowPlayingStore()
        let bridge = SpotifyBridge(store: store, runner: runner, isRunning: { true })
        var active: [Bool] = []
        bridge.onActiveChanged = { active.append($0) }
        bridge.start()
        bridge.stop()
        XCTAssertTrue(store.permissionDenied)
        XCTAssertEqual(active, [false])
    }

    func testCoordinatorUsesStandaloneWhenSpotifyIsNotRunning() {
        let runner = PlaybackFakeRunner()
        let store = NowPlayingStore()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("spin-c-\(UUID().uuidString)")
        let name = "spin.playback.coord.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let coordinator = PlaybackCoordinator(
            store: store, runner: runner, isRunning: { false }, artworkDirectory: directory, defaults: defaults)
        store.commandHandler = coordinator
        coordinator.start()
        XCTAssertEqual(store.snapshot.source, .standalone)
        XCTAssertEqual(store.snapshot.status, .playing)
        XCTAssertEqual(store.artwork?.id, "builtin:0")
        store.perform(.next)
        XCTAssertEqual(store.snapshot.track?.id, "builtin:1")
        store.perform(.playPause)
        XCTAssertEqual(store.snapshot.status, .paused)
        coordinator.stop()
        XCTAssertEqual(runner.ran, [])
    }
}
