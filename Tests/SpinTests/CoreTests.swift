// CORE (owned by the architect). Packages add their own files under
// Tests/SpinTests/<PackageName>/ and leave this one alone.
import AppKit
import CoreGraphics
import SceneKit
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
        XCTAssertEqual(RenderPolicy.settleTime, 2.5)
        XCTAssertEqual(RenderPolicy.preferredFramesPerSecond(lowPower: false), 60)
        XCTAssertEqual(RenderPolicy.preferredFramesPerSecond(lowPower: true), 30)
        XCTAssertEqual(RenderPolicy.preferredFramesPerSecond(lowPower: false, wallpaper: true, framing: .mid, animating: false), 30)
        XCTAssertEqual(RigMetrics.platterRadiansPerSecond, 3.4907, accuracy: 0.0001)
    }

    func testFieldsStayInRangeAndTile() {
        for field in [
            Field.noise(size: 64, cellsX: 3, cellsY: 5, octaves: 4, seed: 7),
            Field.wood(size: 64, bands: 5, seed: 7),
        ] {
            XCTAssertEqual(field.values.count, 64 * 64)
            XCTAssertGreaterThanOrEqual(field.values.min()!, 0)
            XCTAssertLessThanOrEqual(field.values.max()!, 1)
            XCTAssertGreaterThan(field.values.max()! - field.values.min()!, 0.2)
            XCTAssertEqual(field[64, 3], field[0, 3])
            XCTAssertEqual(field[-1, 70], field[63, 6])
        }
        let first = Field.noise(size: 32, cellsX: 4, cellsY: 4, seed: 1)
        XCTAssertEqual(first.values, Field.noise(size: 32, cellsX: 4, cellsY: 4, seed: 1).values)
        XCTAssertNotEqual(first.values, Field.noise(size: 32, cellsX: 4, cellsY: 4, seed: 2).values)
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: image.colorSpace ?? TextureKit.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return bytes
    }

    func testTextureKitMaps() {
        let flat = Field(width: 16, height: 16, fill: 0.5)
        let normal = TextureKit.normalMap(flat)
        XCTAssertEqual(normal.width, 16)
        XCTAssertEqual(Array(pixel(normal, x: 8, y: 8).prefix(3)), [127, 127, 255])

        let gray = TextureKit.grayscale(flat, low: 0.2, high: 0.6)
        XCTAssertEqual(Int(pixel(gray, x: 3, y: 3)[0]), 102, accuracy: 1)

        let ramp = TextureKit.colorRamp(
            Field(width: 8, height: 8, fill: 1), stops: [(0, .black), (1, NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))])
        XCTAssertEqual(Array(pixel(ramp, x: 2, y: 2).prefix(3)), [255, 0, 0])

        let environment = TextureKit.environment(
            width: 256, zenith: .blue, horizon: .gray, ground: .black,
            lights: [EnvironmentLight(azimuth: 170, elevation: 10, width: 60, height: 40, color: .white)])
        XCTAssertEqual(environment.width, 256)
        XCTAssertEqual(environment.height, 128)

        let material = PBR.material(
            "test", albedo: ramp, roughness: gray, metalness: 1.0, normal: normal, tiling: (2, 3))
        XCTAssertEqual(material.lightingModel, .physicallyBased)
        XCTAssertEqual(material.metalness.contents as? NSNumber, 1)
        XCTAssertEqual(material.diffuse.wrapS, .repeat)
    }

    func testBuiltInFallbackIndexIsStable() {
        let index = BuiltInArtwork.fallbackIndex(forKey: "spotify:local:something")
        XCTAssertEqual(index, BuiltInArtwork.fallbackIndex(forKey: "spotify:local:something"))
        XCTAssertTrue((0..<BuiltInArtwork.count).contains(index))
    }
}
