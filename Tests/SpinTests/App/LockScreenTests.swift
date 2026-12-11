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
        settings.lockScreenEnabled = true
        XCTAssertTrue(AppSettings(defaults: d).lockScreenEnabled)
    }

    func testOldModeMigratesToToggleAndDropsOldKeys() {
        for (mode, expected) in [("off", false), ("card", true), ("auto", true), ("full", true), ("junk", true)] {
            let d = defaults()
            d.set(mode, forKey: SettingsKey.legacyLockScreenMode)
            d.set(75, forKey: SettingsKey.legacyLockScreenBatteryThreshold)
            XCTAssertEqual(AppSettings(defaults: d).lockScreenEnabled, expected, mode)
            XCTAssertNil(d.object(forKey: SettingsKey.legacyLockScreenMode))
            XCTAssertNil(d.object(forKey: SettingsKey.legacyLockScreenBatteryThreshold))
        }
    }

    func testOldToggleMigratesAndStoredValueWins() {
        let off = defaults()
        off.set(false, forKey: SettingsKey.legacyLockScreenEnabled)
        XCTAssertFalse(AppSettings(defaults: off).lockScreenEnabled)
        let on = defaults()
        on.set(true, forKey: SettingsKey.legacyLockScreenEnabled)
        XCTAssertTrue(AppSettings(defaults: on).lockScreenEnabled)
        // The old mode wins over the old toggle; the new key wins over both.
        let both = defaults()
        both.set(false, forKey: SettingsKey.legacyLockScreenEnabled)
        both.set("full", forKey: SettingsKey.legacyLockScreenMode)
        XCTAssertTrue(AppSettings(defaults: both).lockScreenEnabled)
        let stored = defaults()
        stored.set("off", forKey: SettingsKey.legacyLockScreenMode)
        stored.set(true, forKey: SettingsKey.liveLockScreen)
        XCTAssertTrue(AppSettings(defaults: stored).lockScreenEnabled)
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

    // MARK: Frame rate

    func testFramesPerSecondFollowsPower() {
        func fps(ac: Bool, low: Bool) -> Int {
            LockScreenPolicy.framesPerSecond(power: LockScreenPower(onACPower: ac, lowPowerMode: low))
        }
        XCTAssertEqual(fps(ac: true, low: false), 60)
        XCTAssertEqual(fps(ac: false, low: false), 30)
        XCTAssertEqual(fps(ac: true, low: true), 30)
        XCTAssertEqual(fps(ac: false, low: true), 30)
    }

    // MARK: Other windows

    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let level = 2_147_483_628

    private func window(
        pid: Int32 = 99, layer: Int? = nil, alpha: Double = 1, _ bounds: CGRect
    ) -> ForeignWindow {
        ForeignWindow(ownerPID: pid, layer: layer ?? level, alpha: alpha, bounds: bounds)
    }

    private func rects(_ windows: [ForeignWindow], screen: CGRect? = nil) -> [CGRect] {
        LockScreenHoles.rects(windows: windows, ownPID: 1, shieldingLevel: level, screen: screen ?? self.screen)
    }

    func testMusicPanelBecomesPaddedHoleInViewCoordinates() {
        // 350 x 244 panel, centred, top edge 50 % down: CG y = 450.
        let panel = CGRect(x: 545, y: 450, width: 350, height: 244)
        let result = rects([window(panel)])
        // View y is flipped: bottom = 900 - 694 = 206. Padded by 12 on every side.
        XCTAssertEqual(result, [CGRect(x: 533, y: 194, width: 374, height: 268)])
    }

    func testIgnoresSystemOwnersAndTinyWindows() {
        let small = CGRect(x: 100, y: 100, width: 200, height: 120)
        XCTAssertTrue(rects([ForeignWindow(ownerPID: 99, layer: level, alpha: 1, bounds: small, ownerName: "Window Server")]).isEmpty)
        XCTAssertTrue(rects([ForeignWindow(ownerPID: 99, layer: level, alpha: 1, bounds: small, ownerName: "loginwindow")]).isEmpty)
        XCTAssertTrue(rects([window(CGRect(x: 100, y: 100, width: 24, height: 24))]).isEmpty)
    }

    func testConversionHandlesAScreenWithAnOffset() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let global = CGRect(x: 1440 + 100, y: -200 + 50, width: 300, height: 200)
        XCTAssertEqual(
            LockScreenHoles.contentRect(fromGlobal: global, screen: second),
            CGRect(x: 100, y: 1080 - 50 - 200, width: 300, height: 200))
        XCTAssertEqual(rects([window(global)], screen: second).count, 1)
        // A window on the first screen is not on this one.
        XCTAssertTrue(rects([window(CGRect(x: 100, y: 100, width: 300, height: 200))], screen: second).isEmpty)
    }

    func testFilterSkipsOurWindowsLowLayersFadedAndBigShields() {
        let box = CGRect(x: 500, y: 300, width: 300, height: 200)
        XCTAssertEqual(rects([window(box)]).count, 1)
        XCTAssertTrue(rects([window(pid: 1, box)]).isEmpty)  // ours
        XCTAssertTrue(rects([window(layer: level - 2, box)]).isEmpty)
        XCTAssertEqual(rects([window(layer: level - 1, box)]).count, 1)
        XCTAssertTrue(rects([window(layer: 0, box)]).isEmpty)
        XCTAssertTrue(rects([window(alpha: 0.01, box)]).isEmpty)
        XCTAssertEqual(rects([window(alpha: 0.5, box)]).count, 1)
        // 70 % or more of the width or the height is a shield.
        XCTAssertTrue(rects([window(screen)]).isEmpty)
        XCTAssertTrue(rects([window(CGRect(x: 0, y: 100, width: 1008, height: 100))]).isEmpty)
        XCTAssertTrue(rects([window(CGRect(x: 100, y: 0, width: 100, height: 630))]).isEmpty)
        XCTAssertEqual(rects([window(CGRect(x: 0, y: 100, width: 1007, height: 100))]).count, 1)
        // Empty windows are skipped.
        XCTAssertTrue(rects([window(CGRect(x: 10, y: 10, width: 0, height: 50))]).isEmpty)
    }

    func testHolesStayInsideTheScreen() {
        let atEdge = CGRect(x: 0, y: 0, width: 200, height: 100)  // top left corner
        XCTAssertEqual(rects([window(atEdge)]), [CGRect(x: 0, y: 788, width: 212, height: 112)])
        let hanging = CGRect(x: 1340, y: 850, width: 200, height: 100)  // partly off the bottom right
        let result = rects([window(hanging)])
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(CGRect(origin: .zero, size: screen.size).contains(result[0]))
    }

    func testChangeDetectionIgnoresOrderAndSubPointNoise() {
        let a = CGRect(x: 10, y: 20, width: 100, height: 50)
        let b = CGRect(x: 300, y: 40, width: 80, height: 80)
        XCTAssertFalse(LockScreenHoles.changed([a, b], [b, a]))
        XCTAssertFalse(LockScreenHoles.changed([a], [a.offsetBy(dx: 0.2, dy: -0.3)]))
        XCTAssertTrue(LockScreenHoles.changed([a], [a.offsetBy(dx: 2, dy: 0)]))
        XCTAssertTrue(LockScreenHoles.changed([a], [a, b]))
        XCTAssertTrue(LockScreenHoles.changed([], [a]))
        XCTAssertFalse(LockScreenHoles.changed([], []))
    }

    func testRectsAreSortedSoTheSameSetComparesEqual() {
        let one = window(CGRect(x: 100, y: 100, width: 100, height: 100))
        let two = window(CGRect(x: 600, y: 300, width: 100, height: 100))
        XCTAssertEqual(rects([one, two]), rects([two, one]))
    }

    func testWindowInfoIsReadFromTheWindowListEntry() throws {
        let info: [String: Any] = [
            kCGWindowOwnerPID as String: NSNumber(value: 4242), kCGWindowLayer as String: NSNumber(value: 2_147_483_628),
            kCGWindowAlpha as String: NSNumber(value: 0.8),
            kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300, "Height": 200] as [String: Any],
        ]
        let window = try XCTUnwrap(ForeignWindow(info: info))
        XCTAssertEqual(window, ForeignWindow(ownerPID: 4242, layer: 2_147_483_628, alpha: 0.8, bounds: CGRect(x: 10, y: 20, width: 300, height: 200)))
        XCTAssertNil(ForeignWindow(info: [kCGWindowOwnerPID as String: NSNumber(value: 1)]))
    }

    func testScanScheduleIsFastForFiveSecondsThenSlow() {
        XCTAssertEqual(LockScreenScan.nextInterval(elapsed: 0), 0.5)
        XCTAssertEqual(LockScreenScan.nextInterval(elapsed: 4.9), 0.5)
        XCTAssertEqual(LockScreenScan.nextInterval(elapsed: 5), 2)
        XCTAssertEqual(LockScreenScan.nextInterval(elapsed: 600), 2)
    }

    // MARK: Geometry

    func testMaskRectIsBottomCentre() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = LockScreenGeometry.maskRect(in: screen)
        XCTAssertEqual(rect.size, LockScreenGeometry.maskSize)
        XCTAssertEqual(rect.midX, 960, accuracy: 0.001)
        XCTAssertEqual(rect.minY, LockScreenGeometry.maskBottomInset, accuracy: 0.001)
        XCTAssertTrue(screen.contains(rect))
    }

    func testHolesListPasswordAreaFirstThenOthers() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let other = CGRect(x: 100, y: 300, width: 200, height: 100)
        let holes = LockScreenGeometry.holes(in: bounds, others: [other])
        XCTAssertEqual(holes.count, 2)
        XCTAssertEqual(holes[0].rect, LockScreenGeometry.maskRect(in: bounds))
        XCTAssertEqual(holes[1], LockScreenHole(rect: other, cornerRadius: 22, feather: 24))
    }

    func testMaskImageIsOpaqueAwayFromHolesAndClearInsideThem() throws {
        let size = CGSize(width: 1000, height: 600)
        let other = CGRect(x: 100, y: 300, width: 200, height: 120)
        let holes = LockScreenGeometry.holes(in: CGRect(origin: .zero, size: size), others: [other])
        let image = try XCTUnwrap(LockScreenGeometry.maskImage(size: size, holes: holes, scale: 0.25))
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
        let password = holes[0].rect
        XCTAssertLessThan(alpha(x: Int(password.midX / 4), yFromBottom: Int(password.midY / 4)), 8)
        XCTAssertLessThan(alpha(x: Int(other.midX / 4), yFromBottom: Int(other.midY / 4)), 8)
        XCTAssertGreaterThan(alpha(x: 5, yFromBottom: 140), 247)
        XCTAssertGreaterThan(alpha(x: Int(password.midX / 4), yFromBottom: 140), 247)
        XCTAssertGreaterThan(alpha(x: 200, yFromBottom: 100), 247)
    }

    // MARK: Clock

    func testClockLayoutSitsAtTopCentre() {
        let layout = LockScreenClockLayout.make(in: CGSize(width: 1600, height: 1000))
        XCTAssertEqual(layout.centerX, 800, accuracy: 0.001)
        XCTAssertEqual(layout.dateFontSize, 22)
        XCTAssertEqual(layout.timeFontSize, 105, accuracy: 0.001)
        // Date baseline 9 % below the top, so 910 up from the bottom.
        XCTAssertEqual(layout.dateBaselineY, 910, accuracy: 0.001)
        // The time sits below the date: 90 + 16 + 0.72 * 105 below the top.
        XCTAssertEqual(layout.timeBaselineY, 1000 - (90 + 16 + 75.6), accuracy: 0.001)
        XCTAssertLessThan(layout.timeBaselineY, layout.dateBaselineY)
        XCTAssertGreaterThan(layout.timeBaselineY, 1000 / 2)
    }

    func testClockLayoutScalesWithHeight() {
        let small = LockScreenClockLayout.make(in: CGSize(width: 800, height: 500))
        let big = LockScreenClockLayout.make(in: CGSize(width: 1600, height: 1000))
        XCTAssertEqual(big.timeFontSize, small.timeFontSize * 2, accuracy: 0.001)
        XCTAssertEqual(1000 - big.dateBaselineY, 2 * (500 - small.dateBaselineY), accuracy: 0.001)
    }

    func testClockTextFollowsLocaleHourStyle() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        // Thursday, 10 December 2026, 15:07 UTC.
        let date = Date(timeIntervalSince1970: 1_796_915_220)
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(LockScreenClock.dateText(for: date, locale: us, timeZone: zone), "Thursday, December 10")
        XCTAssertEqual(LockScreenClock.timeText(for: date, locale: us, timeZone: zone), "3:07")
        let gb = Locale(identifier: "en_GB")
        XCTAssertEqual(LockScreenClock.timeText(for: date, locale: gb, timeZone: zone), "15:07")
    }

    func testNextMinuteDelayLandsJustPastTheBoundary() {
        let slack = LockScreenClock.boundarySlack
        // 12:00:00 exactly: a full minute away.
        XCTAssertEqual(LockScreenClock.delayToNextMinute(from: Date(timeIntervalSince1970: 1_799_999_940)), 60 + slack, accuracy: 0.0001)
        // 20 s into the minute.
        XCTAssertEqual(LockScreenClock.delayToNextMinute(from: Date(timeIntervalSince1970: 1_799_999_940 + 20)), 40 + slack, accuracy: 0.0001)
        // 59.5 s into the minute.
        XCTAssertEqual(LockScreenClock.delayToNextMinute(from: Date(timeIntervalSince1970: 1_799_999_940 + 59.5)), 0.5 + slack, accuracy: 0.0001)
        for offset in stride(from: 0.0, to: 120, by: 7.3) {
            let delay = LockScreenClock.delayToNextMinute(from: Date(timeIntervalSince1970: 1_799_999_940 + offset))
            XCTAssertGreaterThan(delay, 0)
            XCTAssertLessThanOrEqual(delay, 60 + slack + 0.0001)
        }
    }

    // MARK: Still

    func testStillKeyIsSceneFramingAndSizeOnly() {
        let size = CGSize(width: 3024, height: 1964)
        let base = LockScreenStillKey(scene: .listeningRoom, framing: .mid, pixelSize: size)
        XCTAssertEqual(base, LockScreenStillKey(scene: .listeningRoom, framing: .mid, pixelSize: size))
        XCTAssertNotEqual(base, LockScreenStillKey(scene: .afterHours, framing: .mid, pixelSize: size))
        XCTAssertNotEqual(base, LockScreenStillKey(scene: .listeningRoom, framing: .close, pixelSize: size))
        XCTAssertNotEqual(base, LockScreenStillKey(scene: .listeningRoom, framing: .mid, pixelSize: CGSize(width: 2560, height: 1664)))
        // The turntable has no framings, so its framing never matters.
        XCTAssertEqual(
            LockScreenStillKey(scene: .turntable, framing: .wide, pixelSize: size),
            LockScreenStillKey(scene: .turntable, framing: .close, pixelSize: size))
    }

    func testStillKeyChangesWithCovers() {
        let size = CGSize(width: 3024, height: 1964)
        let base = LockScreenStillKey(scene: .turntable, framing: .mid, pixelSize: size, artworkID: "a", recentIDs: ["b"])
        XCTAssertEqual(base, LockScreenStillKey(scene: .turntable, framing: .mid, pixelSize: size, artworkID: "a", recentIDs: ["b"]))
        XCTAssertNotEqual(base, LockScreenStillKey(scene: .turntable, framing: .mid, pixelSize: size, artworkID: nil, recentIDs: ["b"]))
        XCTAssertNotEqual(base, LockScreenStillKey(scene: .turntable, framing: .mid, pixelSize: size, artworkID: "a", recentIDs: ["b", "c"]))
    }

    func testTightMaskIsSmallerAndSharper() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let tight = LockScreenGeometry.holes(in: screen, others: [], blended: false)[0]
        let wide = LockScreenGeometry.holes(in: screen, others: [])[0]
        XCTAssertLessThan(tight.rect.width, wide.rect.width)
        XCTAssertLessThan(tight.feather, wide.feather)
    }

    func testStillInputOnlyDiffersInSpinAndProgress() {
        let live = SceneInput(isSpinning: true, artwork: nil, recents: [], framing: .close, transparent: false, progress: 0.6)
        let still = LockScreenSceneBuilder.stillInput(from: live)
        XCTAssertFalse(still.isSpinning)
        XCTAssertEqual(still.progress, 0)
        var same = still
        same.isSpinning = live.isSpinning
        same.progress = live.progress
        XCTAssertEqual(same, live)
    }

    func testStillFilesAreUniqueAndRotateKeepsNewestTwo() throws {
        let dir = try tempDirectory()
        var urls: [URL] = []
        for i in 0..<4 {
            let url = LockScreenFiles.newFileURL(in: dir, now: Date(timeIntervalSince1970: 1_000 + Double(i)))
            try Data([1]).write(to: url)
            urls.append(url)
        }
        XCTAssertEqual(Set(urls).count, 4)
        try Data([1]).write(to: dir.appendingPathComponent("keep.txt"))
        let removed = LockScreenFiles.rotate(in: dir)
        XCTAssertEqual(Set(removed.map(\.lastPathComponent)), Set(urls.prefix(2).map(\.lastPathComponent)))
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(left, (urls.suffix(2).map(\.lastPathComponent) + ["keep.txt"]).sorted())
    }

    func testOnlyPlainImageFilesAreRestorable() throws {
        let dir = try tempDirectory()
        let image = dir.appendingPathComponent("a.JPG")
        try Data([1]).write(to: image)
        let video = dir.appendingPathComponent("aerial.mov")
        try Data([1]).write(to: video)
        XCTAssertTrue(LockScreenWallpaper.isRestorable(image))
        XCTAssertFalse(LockScreenWallpaper.isRestorable(video))
        XCTAssertFalse(LockScreenWallpaper.isRestorable(dir))
        XCTAssertFalse(LockScreenWallpaper.isRestorable(dir.appendingPathComponent("missing.png")))
        XCTAssertFalse(LockScreenWallpaper.isRestorable(URL(string: "https://example.com/a.png")!))
    }

    func testStillIsNeverRecordedAsAnOriginal() throws {
        let folder = try tempDirectory()
        let store = OriginalWallpaperStore(defaults: defaults(), folder: folder)
        let ours = LockScreenFiles.newFileURL(in: folder)
        XCTAssertFalse(store.recordIfForeign(WallpaperRecord(url: ours, scaling: 0, allowClipping: true, fill: nil), screen: "a@1"))
        XCTAssertTrue(store.screenKeys.isEmpty)
    }

    // MARK: Debug knobs and holes switch

    func testDebugKnobsDefaultAndOverride() {
        let d = defaults()
        XCTAssertEqual(LockScreenDebug.spaceLevel(d), 400)
        XCTAssertEqual(LockScreenDebug.windowLevel(d, shielding: 2147483628), 2147483628)
        XCTAssertFalse(LockScreenDebug.foreignHolesEnabled(d))
        d.set(150, forKey: "debug.lockSpaceLevel")
        d.set(25, forKey: "debug.lockWindowLevel")
        d.set(true, forKey: "debug.lockForeignHoles")
        XCTAssertEqual(LockScreenDebug.spaceLevel(d), 150)
        XCTAssertEqual(LockScreenDebug.windowLevel(d, shielding: 2147483628), 25)
        XCTAssertTrue(LockScreenDebug.foreignHolesEnabled(d))
        // Zero is a real value, not "unset".
        d.set(0, forKey: "debug.lockSpaceLevel")
        XCTAssertEqual(LockScreenDebug.spaceLevel(d), 0)
    }

    func testWindowLogLine() {
        let window = ForeignWindow(
            ownerPID: 9, layer: 2147483627, alpha: 1, bounds: CGRect(x: 10, y: 20, width: 350, height: 244), ownerName: "Widget")
        XCTAssertEqual(window.logDescription, "Widget layer=2147483627 bounds=10,20 350x244")
    }
}
