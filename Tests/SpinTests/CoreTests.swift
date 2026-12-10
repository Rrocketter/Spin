// CORE (owned by the architect). Packages add their own files under
// Tests/SpinTests/<PackageName>/ and leave this one alone.
import CoreGraphics
import XCTest

@testable import Spin

final class CoreTests: XCTestCase {
    private func cover(_ id: String) -> Cover {
        let image = TextureKit.draw(width: 2, height: 2) { _ in }
        return Cover(id: id, image: image)
    }

    private func track(duration: TimeInterval = 200) -> Track {
        Track(id: "t", title: "T", artist: "A", album: "B", duration: duration, artworkURL: nil)
    }

    func testPositionExtrapolatesOnlyWhilePlaying() {
        let start = Date(timeIntervalSince1970: 1_000)
        var snapshot = PlaybackSnapshot(
            source: .spotify, status: .playing, track: track(), position: 10, sampledAt: start)
        XCTAssertEqual(snapshot.position(at: start.addingTimeInterval(5)), 15, accuracy: 0.001)
        XCTAssertEqual(snapshot.position(at: start.addingTimeInterval(500)), 200, accuracy: 0.001)
        XCTAssertEqual(snapshot.progress(at: start.addingTimeInterval(90)), 0.5, accuracy: 0.001)
        snapshot.status = .paused
        XCTAssertEqual(snapshot.position(at: start.addingTimeInterval(5)), 10, accuracy: 0.001)
    }

    func testProgressIsZeroWithoutDuration() {
        let snapshot = PlaybackSnapshot(
            source: .spotify, status: .playing, track: track(duration: 0), position: 10, sampledAt: Date())
        XCTAssertEqual(snapshot.progress(), 0)
    }

    func testShowArtworkPushesPreviousCoverToRecents() {
        let store = NowPlayingStore()
        store.showArtwork(cover("a"))
        XCTAssertTrue(store.recents.isEmpty)
        store.showArtwork(cover("b"))
        store.showArtwork(cover("c"))
        XCTAssertEqual(store.artwork?.id, "c")
        XCTAssertEqual(store.recents.map(\.id), ["b", "a"])
        // Going back to an older record removes it from the stack.
        store.showArtwork(cover("a"))
        XCTAssertEqual(store.recents.map(\.id), ["c", "b"])
    }

    func testRecentsAreCappedAndDeduped() {
        let store = NowPlayingStore()
        store.showArtwork(cover("now"))
        store.setRecents(["1", "2", "2", "now", "3", "4", "5", "6"].map(cover))
        XCTAssertEqual(store.recents.map(\.id), ["1", "2", "3", "4", "5"])
    }

    func testHideArtWhenPausedOnlyHidesCurrentArt() {
        let paused = PlaybackSnapshot(
            source: .spotify, status: .paused, track: track(), position: 50, sampledAt: Date())
        let hidden = SceneInput.make(
            snapshot: paused, artwork: cover("a"), recents: [cover("b")], framing: .wide,
            transparent: false, hideArtWhenPaused: true)
        XCTAssertNil(hidden.artwork)
        XCTAssertEqual(hidden.recents.map(\.id), ["b"])
        XCTAssertFalse(hidden.isSpinning)
        XCTAssertEqual(hidden.progress, 0.25, accuracy: 0.001)

        let shown = SceneInput.make(
            snapshot: paused, artwork: cover("a"), recents: [], framing: .wide,
            transparent: false, hideArtWhenPaused: false)
        XCTAssertEqual(shown.artwork?.id, "a")
    }

    func testTransparentModeForcesTurntableAndMidFraming() {
        let defaults = UserDefaults(suiteName: "spin.tests.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        settings.scene = .afterHours
        settings.framing = .close
        XCTAssertEqual(settings.effectiveScene, .afterHours)
        XCTAssertEqual(settings.effectiveFraming, .close)
        settings.transparent = true
        XCTAssertEqual(settings.effectiveScene, .turntable)
        XCTAssertEqual(settings.effectiveFraming, .mid)
        settings.select(scene: .listeningRoom)
        XCTAssertFalse(settings.transparent)
        XCTAssertEqual(AppSettings(defaults: defaults).scene, .listeningRoom)
    }

    func testRenderPolicy() {
        XCTAssertTrue(RenderPolicy.isPaused(scene: .listeningRoom, lowPower: true))
        XCTAssertTrue(RenderPolicy.isPaused(scene: .afterHours, lowPower: true))
        XCTAssertFalse(RenderPolicy.isPaused(scene: .turntable, lowPower: true))
        XCTAssertFalse(RenderPolicy.isPaused(scene: .listeningRoom, lowPower: false))
        XCTAssertEqual(RigMetrics.platterRadiansPerSecond, 3.4907, accuracy: 0.0001)
    }

    func testBuiltInFallbackIndexIsStable() {
        let index = BuiltInArtwork.fallbackIndex(forKey: "spotify:local:something")
        XCTAssertEqual(index, BuiltInArtwork.fallbackIndex(forKey: "spotify:local:something"))
        XCTAssertTrue((0..<BuiltInArtwork.count).contains(index))
    }
}
