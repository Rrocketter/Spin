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
        XCTAssertEqual(settings.lockScreenMode, .auto)
        XCTAssertEqual(settings.lockScreenBatteryThreshold, 50)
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

    func testLockScreenSettingsPersist() {
        let d = defaults()
        let settings = AppSettings(defaults: d)
        settings.lockScreenMode = .full
        settings.lockScreenBatteryThreshold = 75
        let again = AppSettings(defaults: d)
        XCTAssertEqual(again.lockScreenMode, .full)
        XCTAssertEqual(again.lockScreenBatteryThreshold, 75)
    }

    func testOldToggleMigratesToMode() {
        let off = defaults()
        off.set(false, forKey: SettingsKey.legacyLockScreenEnabled)
        XCTAssertEqual(AppSettings(defaults: off).lockScreenMode, .off)
        let on = defaults()
        on.set(true, forKey: SettingsKey.legacyLockScreenEnabled)
        XCTAssertEqual(AppSettings(defaults: on).lockScreenMode, .auto)
        // A stored mode wins over the old toggle; a bad threshold falls back.
        off.set("card", forKey: SettingsKey.lockScreenMode)
        off.set(33, forKey: SettingsKey.lockScreenBatteryThreshold)
        let settings = AppSettings(defaults: off)
        XCTAssertEqual(settings.lockScreenMode, .card)
        XCTAssertEqual(settings.lockScreenBatteryThreshold, 50)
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

    func testRemoveStillsDeletesOnlyOurPNGs() throws {
        let dir = try tempDirectory()
        let still = dir.appendingPathComponent("spin-000-abc.png")
        let other = dir.appendingPathComponent("notes.txt")
        try Data([1]).write(to: still)
        try Data([1]).write(to: other)
        XCTAssertEqual(LockScreenFiles.removeStills(in: dir).map(\.lastPathComponent), [still.lastPathComponent])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["notes.txt"])
    }

    func testRemoveAllClearsRecords() throws {
        let store = OriginalWallpaperStore(defaults: defaults(), folder: try tempDirectory())
        store.recordIfForeign(WallpaperRecord(url: URL(fileURLWithPath: "/a.png"), scaling: 0, allowClipping: true, fill: nil), screen: "A")
        store.removeAll()
        XCTAssertTrue(store.screenKeys.isEmpty)
    }

    func testRemoveForgetsOneScreenOnly() throws {
        let store = OriginalWallpaperStore(defaults: defaults(), folder: try tempDirectory())
        let record = WallpaperRecord(url: URL(fileURLWithPath: "/a.png"), scaling: 0, allowClipping: true, fill: nil)
        store.recordIfForeign(record, screen: "A@1")
        store.recordIfForeign(record, screen: "A@2")
        store.remove(screen: "A@1")
        XCTAssertEqual(store.screenKeys, ["A@2"])
    }

    // MARK: Layout decision

    private func power(ac: Bool, battery: Int?, low: Bool = false) -> LockScreenPower {
        LockScreenPower(onACPower: ac, batteryPercent: battery, lowPowerMode: low)
    }

    func testOffAndFixedModes() {
        let p = power(ac: true, battery: 100)
        XCTAssertNil(LockScreenPolicy.layout(mode: .off, power: p, threshold: 50))
        XCTAssertEqual(LockScreenPolicy.layout(mode: .card, power: p, threshold: 50), .card)
        XCTAssertEqual(LockScreenPolicy.layout(mode: .full, power: power(ac: false, battery: 5, low: true), threshold: 50), .full)
    }

    func testAutoUsesFullOnlyOnACWithEnoughChargeAndNoLowPower() {
        func layout(_ p: LockScreenPower, _ threshold: Int = 50) -> LockScreenLayout? {
            LockScreenPolicy.layout(mode: .auto, power: p, threshold: threshold)
        }
        XCTAssertEqual(layout(power(ac: true, battery: 80)), .full)
        XCTAssertEqual(layout(power(ac: true, battery: 50)), .full)  // threshold counts
        XCTAssertEqual(layout(power(ac: true, battery: 49)), .card)
        XCTAssertEqual(layout(power(ac: false, battery: 90)), .card)
        XCTAssertEqual(layout(power(ac: true, battery: 90, low: true)), .card)
        XCTAssertEqual(layout(power(ac: true, battery: 60), 75), .card)
        XCTAssertEqual(layout(power(ac: true, battery: 100), 100), .full)
        // A desktop without a battery counts as charged, but only on AC power.
        XCTAssertEqual(layout(power(ac: true, battery: nil)), .full)
        XCTAssertEqual(layout(power(ac: true, battery: nil, low: true)), .card)
        XCTAssertEqual(layout(power(ac: false, battery: nil)), .card)
    }

    func testThresholdChoices() {
        XCTAssertEqual(LockScreenPolicy.thresholds, [25, 50, 75, 100])
        XCTAssertTrue(LockScreenPolicy.thresholds.contains(LockScreenPolicy.defaultThreshold))
    }

    // MARK: Geometry

    func testCardFrameIsCentredAndSitsAt58Percent() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let card = LockScreenGeometry.cardFrame(in: screen)
        XCTAssertEqual(card.size, CGSize(width: 520, height: 300))
        XCTAssertEqual(card.midX, 720, accuracy: 0.001)
        // Centre is 58% down from the top: 900 - 522 = 378 from the bottom.
        XCTAssertEqual(card.midY, 378, accuracy: 0.001)
        XCTAssertTrue(screen.contains(card))
        // The same on a screen that does not start at the origin.
        let shifted = LockScreenGeometry.cardFrame(in: screen.offsetBy(dx: 100, dy: -200))
        XCTAssertEqual(shifted.origin.x, card.origin.x + 100, accuracy: 0.001)
        XCTAssertEqual(shifted.origin.y, card.origin.y - 200, accuracy: 0.001)
    }

    func testMaskRectIsBottomCentre() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = LockScreenGeometry.maskRect(in: screen)
        XCTAssertEqual(rect.size, CGSize(width: 360, height: 260))
        XCTAssertEqual(rect.midX, 960, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 40, accuracy: 0.001)
        XCTAssertTrue(screen.contains(rect))
    }

    func testMaskImageIsOpaqueAwayFromTheHoleAndClearInsideIt() throws {
        let size = CGSize(width: 1000, height: 600)
        let image = try XCTUnwrap(LockScreenGeometry.maskImage(size: size, scale: 0.25))
        XCTAssertEqual(image.width, 250)
        XCTAssertEqual(image.height, 150)
        func alpha(x: Int, yFromBottom: Int) -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: -x, y: -yFromBottom, width: image.width, height: image.height))
            return pixel[3]
        }
        let hole = LockScreenGeometry.maskRect(in: CGRect(origin: .zero, size: size))
        XCTAssertLessThan(alpha(x: Int(hole.midX / 4), yFromBottom: Int(hole.midY / 4)), 8)
        XCTAssertGreaterThan(alpha(x: 5, yFromBottom: 140), 247)
        XCTAssertGreaterThan(alpha(x: Int(hole.midX / 4), yFromBottom: 140), 247)
    }
}
