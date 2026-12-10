import CoreGraphics
import ImageIO
import XCTest
@testable import Spin

final class LockScreenTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "spin.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        addTeardownBlock { d.removePersistentDomain(forName: name) }
        return d
    }

    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("spin-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: Migration and display mode

    func testNewInstallStartsInWallpaperMode() {
        let settings = AppSettings(defaults: defaults())
        XCTAssertEqual(settings.displayMode, .wallpaper)
        XCTAssertTrue(settings.pinToDesktop)
        XCTAssertFalse(settings.transparent)
        XCTAssertTrue(settings.lockScreenEnabled)
    }

    func testMigrationMovesExistingInstallOnceOnly() {
        let d = defaults()
        d.set(false, forKey: SettingsKey.pinToDesktop)
        d.set(true, forKey: SettingsKey.transparent)
        XCTAssertEqual(AppSettings(defaults: d).displayMode, .wallpaper)
        // The user picks another mode afterwards: the migration must not run again.
        let settings = AppSettings(defaults: d)
        settings.displayMode = .window
        let again = AppSettings(defaults: d)
        XCTAssertEqual(again.displayMode, .window)
        XCTAssertTrue(d.bool(forKey: SettingsKey.wallpaperDefaultMigrated))
    }

    func testLockScreenSettingPersists() {
        let d = defaults()
        let settings = AppSettings(defaults: d)
        settings.lockScreenEnabled = false
        XCTAssertFalse(AppSettings(defaults: d).lockScreenEnabled)
    }

    func testDisplayModeMapsOntoExistingSettings() {
        let settings = AppSettings(defaults: defaults())
        settings.displayMode = .floating
        XCTAssertTrue(settings.transparent)
        XCTAssertFalse(settings.pinToDesktop)
        settings.displayMode = .window
        XCTAssertFalse(settings.transparent)
        XCTAssertFalse(settings.pinToDesktop)
        settings.displayMode = .wallpaper
        XCTAssertFalse(settings.transparent)
        XCTAssertTrue(settings.pinToDesktop)
        // The pinned transparent window is shown as Floating.
        XCTAssertEqual(DisplayMode(transparent: true, pinToDesktop: true), .floating)
    }

    // MARK: Original wallpaper bookkeeping

    func testOriginalIsRecordedAndOurFilesNever() throws {
        let folder = try tempDirectory()
        let store = OriginalWallpaperStore(defaults: defaults(), folder: folder)
        let mine = WallpaperRecord(url: URL(fileURLWithPath: "/Users/x/Pictures/sea.heic"), scaling: 2, allowClipping: false, fill: [1, 0, 0, 1])
        XCTAssertTrue(store.recordIfForeign(mine, screen: "A"))
        XCTAssertFalse(store.recordIfForeign(mine, screen: "A"))
        XCTAssertEqual(store.original(for: "A"), mine)

        let ours = WallpaperRecord(url: folder.appendingPathComponent("spin-1.png"), scaling: 0, allowClipping: true, fill: nil)
        XCTAssertFalse(store.recordIfForeign(ours, screen: "A"))
        XCTAssertFalse(store.recordIfForeign(ours, screen: "B"))
        XCTAssertEqual(store.original(for: "A"), mine)
        XCTAssertNil(store.original(for: "B"))
    }

    func testNewForeignPictureReplacesOldOriginal() throws {
        let store = OriginalWallpaperStore(defaults: defaults(), folder: try tempDirectory())
        let first = WallpaperRecord(url: URL(fileURLWithPath: "/a.png"), scaling: 0, allowClipping: true, fill: nil)
        let second = WallpaperRecord(url: URL(fileURLWithPath: "/b.png"), scaling: 0, allowClipping: true, fill: nil)
        store.recordIfForeign(first, screen: "A")
        XCTAssertTrue(store.recordIfForeign(second, screen: "A"))
        XCTAssertEqual(store.original(for: "A"), second)
    }

    func testRestoreOnlyWhereTheCurrentPictureIsOurs() throws {
        let folder = try tempDirectory()
        let store = OriginalWallpaperStore(defaults: defaults(), folder: folder)
        let a = WallpaperRecord(url: URL(fileURLWithPath: "/a.png"), scaling: 0, allowClipping: true, fill: nil)
        store.recordIfForeign(a, screen: "A")
        store.recordIfForeign(a, screen: "B")
        let current = [
            "A": folder.appendingPathComponent("spin-1.png"),
            "B": URL(fileURLWithPath: "/user-changed-it.png"),
            "C": folder.appendingPathComponent("spin-2.png"),  // no saved original
        ]
        XCTAssertEqual(store.screensToRestore(current: current), ["A"])
        // A folder with a similar name is not ours.
        XCTAssertFalse(store.isOurs(URL(fileURLWithPath: folder.path + "-other/spin-1.png")))
    }

    // MARK: Files

    func testFileNamesAreUniqueAndSortInTimeOrder() throws {
        let dir = try tempDirectory()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let first = LockScreenFiles.newFileURL(in: dir, now: now)
        let same = LockScreenFiles.newFileURL(in: dir, now: now)
        let later = LockScreenFiles.newFileURL(in: dir, now: now.addingTimeInterval(5))
        XCTAssertNotEqual(first, same)
        XCTAssertLessThan(first.lastPathComponent, later.lastPathComponent)
        XCTAssertLessThan(same.lastPathComponent, later.lastPathComponent)
    }

    func testRotationKeepsNewestTwoAndLeavesOtherFiles() throws {
        let dir = try tempDirectory()
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let files = (0..<5).map { LockScreenFiles.newFileURL(in: dir, now: base.addingTimeInterval(Double($0))) }
        for file in files { try Data([1]).write(to: file) }
        let other = dir.appendingPathComponent("notes.txt")
        try Data([1]).write(to: other)

        let removed = LockScreenFiles.rotate(in: dir)
        XCTAssertEqual(Set(removed.map(\.lastPathComponent)), Set(files.prefix(3).map(\.lastPathComponent)))
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(left, (files.suffix(2).map(\.lastPathComponent) + ["notes.txt"]).sorted())
        XCTAssertTrue(LockScreenFiles.rotate(in: dir).isEmpty)
    }

    func testWriteProducesPNGAndRotates() throws {
        let dir = try tempDirectory()
        let image = TextureKit.draw(width: 8, height: 8) { _ in }
        var urls: [URL] = []
        for _ in 0..<4 { urls.append(try XCTUnwrap(LockScreenRenderer.write(image, to: dir))) }
        XCTAssertEqual(Set(urls).count, 4)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
    }

    // MARK: Plan

    func testDelayDebouncesAndRespectsMinimumInterval() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(LockScreenPlan.delay(now: now, lastRender: nil), 2)
        XCTAssertEqual(LockScreenPlan.delay(now: now, lastRender: now.addingTimeInterval(-10)), 2)
        XCTAssertEqual(LockScreenPlan.delay(now: now, lastRender: now.addingTimeInterval(-0.5)), 2)
        XCTAssertEqual(LockScreenPlan.delay(now: now, lastRender: now.addingTimeInterval(1)), 3)
    }

    func testArtworkSettledRules() {
        let image = TextureKit.draw(width: 2, height: 2) { _ in }
        let url = URL(string: "https://example.com/a.jpg")!
        let track = Track(id: "t", title: "T", artist: "A", album: "B", duration: 100, artworkURL: url)
        func snap(_ source: PlaybackSource) -> PlaybackSnapshot {
            PlaybackSnapshot(source: source, status: .playing, track: track, position: 0, sampledAt: Date())
        }
        let key = track.albumKey
        XCTAssertFalse(LockScreenPlan.artworkSettled(snapshot: snap(.spotify), artwork: nil))
        // Still showing the previous album's cover.
        XCTAssertFalse(LockScreenPlan.artworkSettled(snapshot: snap(.spotify), artwork: Cover(id: "old", image: image)))
        XCTAssertTrue(LockScreenPlan.artworkSettled(snapshot: snap(.spotify), artwork: Cover(id: key, image: image)))
        XCTAssertTrue(LockScreenPlan.artworkSettled(
            snapshot: snap(.spotify), artwork: Cover(id: ArtworkController.fallbackID(for: key), image: image)))
        XCTAssertTrue(LockScreenPlan.artworkSettled(snapshot: snap(.standalone), artwork: Cover(id: "builtin:2", image: image)))
        XCTAssertTrue(LockScreenPlan.artworkSettled(snapshot: .idle, artwork: Cover(id: "builtin:0", image: image)))
    }

    // MARK: Rendering

    func testStillRendersOffMainThread() throws {
        let done = expectation(description: "rendered")
        let dir = try tempDirectory()
        let cover = Cover(id: "builtin:0", image: BuiltInArtwork.cover(0))
        let input = SceneInput(isSpinning: true, artwork: cover, recents: [], framing: .mid, transparent: false, progress: 0.3)
        let track = Track(id: "t", title: "A long title", artist: "Someone", album: "B", duration: 100, artworkURL: nil)
        LockScreenRenderer.renderStill(
            kind: .turntable, input: input, card: .init(track: track), pixelSize: CGSize(width: 480, height: 300),
            scale: 1, directory: dir
        ) { url in
            XCTAssertTrue(Thread.isMainThread)
            let url = try? XCTUnwrap(url)
            if let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                XCTAssertEqual(image.width, 480)
                XCTAssertEqual(image.height, 300)
            } else {
                XCTFail("no image written")
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
    }
}
