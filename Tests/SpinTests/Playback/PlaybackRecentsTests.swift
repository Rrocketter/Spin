import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Spin

final class PlaybackRecentsTests: XCTestCase {
    private func cover(_ id: String) -> Cover {
        let context = CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return Cover(id: id, image: context.makeImage()!)
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "spin.playback.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    func testPaddingReachesThreeAndSkipsPresentAndCurrent() {
        let ids = PlaybackRecentsStore.paddingIDs(existing: ["x"], currentID: "builtin:0", builtInCount: 6)
        XCTAssertEqual(ids, ["builtin:1", "builtin:2"])
        XCTAssertEqual(PlaybackRecentsStore.paddingIDs(existing: ["a", "b", "c"], currentID: nil, builtInCount: 6), [])
        XCTAssertEqual(
            PlaybackRecentsStore.paddingIDs(existing: ["builtin:0", "builtin:1"], currentID: "builtin:2", builtInCount: 6),
            ["builtin:3"])
    }

    func testPaddedNeverContainsCurrentAndIsAtLeastThree() {
        let list = PlaybackRecentsStore.padded([cover("a"), cover("builtin:0")], currentID: "builtin:0")
        XCTAssertGreaterThanOrEqual(list.count, 3)
        XCTAssertFalse(list.contains { $0.id == "builtin:0" })
        XCTAssertEqual(Set(list.map(\.id)).count, list.count)
    }

    func testRestoreFromDiskCacheAndPersistence() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("spin-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }

        let url = URL(string: "https://i.scdn.co/image/testcover")!
        let loader = ArtworkLoader(directory: directory)
        // Write a real PNG at the cache path.
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, cover("x").image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try (data as Data).write(to: loader.cacheFileURL(for: url))

        let defaults = isolatedDefaults()
        defaults.set([url.absoluteString, "builtin:4", "https://gone.example/none"], forKey: SettingsKey.recentCoverIDs)

        let store = NowPlayingStore()
        store.showArtwork(BuiltInArtwork.coverItem(4))  // current cover must not appear in recents
        let recents = PlaybackRecentsStore(store: store, loader: loader, defaults: defaults)
        let done = expectation(description: "restored")
        recents.restoreAndObserve { done.fulfill() }
        wait(for: [done], timeout: 5)

        let ids = store.recents.map(\.id)
        XCTAssertEqual(ids.first, url.absoluteString)
        XCTAssertFalse(ids.contains("builtin:4"))
        XCTAssertFalse(ids.contains("https://gone.example/none"))
        XCTAssertGreaterThanOrEqual(ids.count, 3)
        XCTAssertEqual(defaults.stringArray(forKey: SettingsKey.recentCoverIDs), ids)

        // A change is persisted.
        store.showArtwork(BuiltInArtwork.coverItem(5))
        XCTAssertEqual(defaults.stringArray(forKey: SettingsKey.recentCoverIDs), store.recents.map(\.id))
        XCTAssertEqual(store.recents.first?.id, "builtin:4")
    }

    func testCacheFileNameIsStableSHA256() {
        let name = ArtworkLoader.cacheFileName(for: URL(string: "https://example.com/a")!)
        XCTAssertEqual(name.count, 64)
        XCTAssertEqual(name, ArtworkLoader.cacheFileName(for: URL(string: "https://example.com/a")!))
    }
}
