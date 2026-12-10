// PACKAGE: app-shell. Pure rules for the live lock screen overlay (spec §9.7):
// the frame rate, the clear holes (the password area and other apps' lock screen
// windows), the scan schedule, the hidden debug knobs, and the bookkeeping that lets
// us put the user's own wallpaper back after the matching still replaced it.
// No AppKit side effects, so tests reach it.
import CoreGraphics
import CoreImage
import Foundation

/// A desktop picture setting, stored so it can be put back.
struct WallpaperRecord: Equatable {
    var url: URL
    /// `NSImageScaling` raw value.
    var scaling: Int
    var allowClipping: Bool
    /// sRGB red, green, blue, alpha, or nil.
    var fill: [Double]?

    fileprivate var dictionary: [String: Any] {
        var result: [String: Any] = ["url": url.absoluteString, "scaling": scaling, "clip": allowClipping]
        if let fill { result["fill"] = fill }
        return result
    }

    init(url: URL, scaling: Int, allowClipping: Bool, fill: [Double]?) {
        self.url = url
        self.scaling = scaling
        self.allowClipping = allowClipping
        self.fill = fill
    }

    fileprivate init?(dictionary: [String: Any]) {
        guard let text = dictionary["url"] as? String, let url = URL(string: text) else { return nil }
        self.init(
            url: url, scaling: dictionary["scaling"] as? Int ?? 0,
            allowClipping: dictionary["clip"] as? Bool ?? true, fill: dictionary["fill"] as? [Double])
    }
}

/// The user's own desktop pictures, one per screen, in UserDefaults.
/// A file inside our own folder is never recorded as an original.
struct OriginalWallpaperStore {
    static let key = "lockScreenOriginalWallpapers"
    let defaults: UserDefaults
    /// Our output folder.
    let folder: URL

    init(defaults: UserDefaults = .standard, folder: URL = LockScreenFiles.defaultDirectory) {
        self.defaults = defaults
        self.folder = folder
    }

    /// True when `url` is a file inside our folder.
    func isOurs(_ url: URL) -> Bool {
        Self.path(url).hasPrefix(Self.path(folder) + "/")
    }

    private static func path(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    var screenKeys: [String] { Array(all.keys) }

    func removeAll() { defaults.removeObject(forKey: Self.key) }

    /// Forgets the record of one screen and Space.
    func remove(screen: String) {
        var records = all
        guard records.removeValue(forKey: screen) != nil else { return }
        save(records)
    }

    func original(for screen: String) -> WallpaperRecord? { all[screen] }

    /// Saves `current` as the original of `screen` unless it is one of our files.
    /// A newer foreign picture replaces the older record: the user changed it.
    /// Returns true when it was saved.
    @discardableResult
    func recordIfForeign(_ current: WallpaperRecord, screen: String) -> Bool {
        guard !isOurs(current.url) else { return false }
        var records = all
        guard records[screen] != current else { return false }
        records[screen] = current
        save(records)
        return true
    }

    /// Screens whose current picture is ours and whose original is known.
    func screensToRestore(current: [String: URL]) -> [String] {
        current.filter { isOurs($0.value) && original(for: $0.key) != nil }.map(\.key).sorted()
    }

    private var all: [String: WallpaperRecord] {
        let stored = defaults.dictionary(forKey: Self.key) as? [String: [String: Any]] ?? [:]
        return stored.compactMapValues(WallpaperRecord.init(dictionary:))
    }

    private func save(_ records: [String: WallpaperRecord]) {
        defaults.set(records.mapValues(\.dictionary), forKey: Self.key)
    }
}

/// Where the stills are written and how many are kept.
enum LockScreenFiles {
    static let keep = 2
    static let prefix = "spin-"

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Spin/LockScreen", isDirectory: true)
    }

    /// A name that has never been used: macOS caches desktop pictures by URL.
    /// The zero padded milliseconds sort in time order.
    static func newFileURL(in directory: URL, now: Date = Date()) -> URL {
        let millis = String(format: "%015ld", Int(now.timeIntervalSince1970 * 1000))
        let unique = UUID().uuidString.prefix(8).lowercased()
        return directory.appendingPathComponent("\(prefix)\(millis)-\(unique).png")
    }

    /// Deletes all but the newest `keep` stills. Returns the deleted files.
    @discardableResult
    static func rotate(in directory: URL, keep: Int = LockScreenFiles.keep) -> [URL] {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let stills = files
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        var removed: [URL] = []
        for file in stills.dropFirst(keep) where (try? manager.removeItem(at: file)) != nil {
            removed.append(file)
        }
        return removed
    }

    /// Deletes every still (`spin-*.png`) in `directory`. Other files stay. Returns the deleted files.
    @discardableResult
    static func removeStills(in directory: URL) -> [URL] {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "png" }
            .filter { (try? manager.removeItem(at: $0)) != nil }
    }
}

/// Which desktop pictures Spin can put back later.
enum LockScreenWallpaper {
    static let stillExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tif", "tiff", "gif", "bmp", "webp"]

    /// True for a plain image file. Aerial videos, folders, albums and dynamic pictures
    /// (the idle asset store) are not restorable, so Spin leaves such a screen alone.
    static func isRestorable(_ url: URL) -> Bool {
        guard url.isFileURL, stillExtensions.contains(url.pathExtension.lowercased()),
            !url.path.contains("/com.apple.idleassetsd/")
        else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
}

/// Hidden knobs, read from UserDefaults only. There is no UI for them.
enum LockScreenDebug {
    static let spaceLevelKey = "debug.lockSpaceLevel"
    static let windowLevelKey = "debug.lockWindowLevel"
    static let foreignHolesKey = "debug.lockForeignHoles"
    static let defaultSpaceLevel = 400

    /// SkyLight space level of the overlay. Default 400.
    static func spaceLevel(_ defaults: UserDefaults = .standard) -> Int {
        (defaults.object(forKey: spaceLevelKey) as? NSNumber)?.intValue ?? defaultSpaceLevel
    }

    /// Window level of the overlay. Default `CGShieldingWindowLevel()`.
    static func windowLevel(_ defaults: UserDefaults = .standard, shielding: Int = Int(CGShieldingWindowLevel())) -> Int {
        (defaults.object(forKey: windowLevelKey) as? NSNumber)?.intValue ?? shielding
    }

    /// Whether other apps' lock screen windows get a clear hole. Default off: the
    /// overlay covers them, so only Spin's own lock screen shows.
    static func foreignHolesEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: foreignHolesKey)
    }
}

/// What the frame rate rule needs to know about power.
struct LockScreenPower: Equatable {
    var onACPower: Bool
    var lowPowerMode: Bool
}

enum LockScreenPolicy {
    /// 60 fps on AC power, 30 fps on battery or in Low Power Mode.
    static func framesPerSecond(power: LockScreenPower) -> Int {
        power.onACPower && !power.lowPowerMode ? 60 : 30
    }
}

/// A clear region of the overlay, in the content view's coordinates (origin bottom left, points).
struct LockScreenHole: Equatable {
    var rect: CGRect
    var cornerRadius: CGFloat
    var feather: CGFloat
}

/// A window of another app, as read from `CGWindowListCopyWindowInfo`. `bounds` has a
/// top left origin in global display coordinates.
struct ForeignWindow: Equatable {
    var ownerPID: Int32
    var layer: Int
    var alpha: Double
    var bounds: CGRect
    /// `kCGWindowOwnerName`; empty when the window list does not give one.
    var ownerName: String = ""

    /// One line for the debug log: owner, layer and bounds.
    var logDescription: String {
        "\(ownerName.isEmpty ? "?" : ownerName) layer=\(layer) bounds=\(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))x\(Int(bounds.height))"
    }

    /// Reads one entry of the window list. Nil when a needed key is missing.
    init?(info: [String: Any]) {
        guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
            let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary)
        else { return nil }
        ownerPID = pid
        self.layer = layer
        alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        self.bounds = bounds
        ownerName = info[kCGWindowOwnerName as String] as? String ?? ""
    }

    init(ownerPID: Int32, layer: Int, alpha: Double, bounds: CGRect, ownerName: String = "") {
        self.ownerName = ownerName
        self.ownerPID = ownerPID
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
    }
}

/// Which other windows leave a hole, and where (spec §9.7).
enum LockScreenHoles {
    static let padding: CGFloat = 12
    static let cornerRadius: CGFloat = 22
    static let feather: CGFloat = 24
    /// Windows this big or bigger (in width or height) are shields, not panels.
    static let maxScreenFraction: CGFloat = 0.7
    static let minimumAlpha = 0.01
    /// Windows smaller than this (in width or height, points) are cursors or overlays, not panels.
    static let minimumSide: CGFloat = 80
    /// System owners whose windows never get a hole (cursor, login window overlays).
    static let ignoredOwners: Set<String> = ["Window Server", "loginwindow"]

    /// Rects in the content view's coordinates for the windows that should stay visible.
    /// `screen` is the overlay's screen in global CG coordinates (top left origin).
    /// A window counts when it is not ours, sits at the shielding level or one below,
    /// is visible, touches the screen and is smaller than 70 % of the screen in both
    /// dimensions. Each rect is padded, kept inside the screen, rounded to whole
    /// points, and the result is sorted so equal sets compare equal.
    static func rects(
        windows: [ForeignWindow], ownPID: Int32, shieldingLevel: Int, screen: CGRect
    ) -> [CGRect] {
        guard screen.width > 0, screen.height > 0 else { return [] }
        let local = CGRect(origin: .zero, size: screen.size)
        let result = windows.compactMap { window -> CGRect? in
            guard window.ownerPID != ownPID, window.layer >= shieldingLevel - 1,
                !ignoredOwners.contains(window.ownerName),
                window.bounds.width >= minimumSide, window.bounds.height >= minimumSide,
                window.alpha > minimumAlpha, window.bounds.width > 0, window.bounds.height > 0,
                window.bounds.width < screen.width * maxScreenFraction,
                window.bounds.height < screen.height * maxScreenFraction,
                window.bounds.intersects(screen)
            else { return nil }
            let converted = contentRect(fromGlobal: window.bounds, screen: screen)
            let padded = converted.insetBy(dx: -padding, dy: -padding).intersection(local)
            guard !padded.isNull, padded.width > 0, padded.height > 0 else { return nil }
            return rounded(padded)
        }
        return sorted(result)
    }

    /// Global CG bounds (top left origin) to the content view's coordinates (bottom left origin).
    static func contentRect(fromGlobal bounds: CGRect, screen: CGRect) -> CGRect {
        CGRect(
            x: bounds.minX - screen.minX, y: screen.maxY - bounds.maxY,
            width: bounds.width, height: bounds.height)
    }

    /// True when the two sets differ after rounding and sorting.
    static func changed(_ old: [CGRect], _ new: [CGRect]) -> Bool {
        sorted(old.map(rounded)) != sorted(new.map(rounded))
    }

    private static func rounded(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(), width: rect.width.rounded(), height: rect.height.rounded())
    }

    private static func sorted(_ rects: [CGRect]) -> [CGRect] {
        rects.sorted { ($0.minX, $0.minY, $0.width, $0.height) < ($1.minX, $1.minY, $1.width, $1.height) }
    }
}

/// How often to look for other lock screen windows while locked.
enum LockScreenScan {
    static let fastInterval: TimeInterval = 0.5
    static let fastDuration: TimeInterval = 5
    static let slowInterval: TimeInterval = 2

    /// Delay before the next scan, `elapsed` seconds after the lock. Every 0.5 s
    /// for the first 5 s, then every 2 s.
    static func nextInterval(elapsed: TimeInterval) -> TimeInterval {
        elapsed < fastDuration ? fastInterval : slowInterval
    }
}

/// Frames in the overlay window's own coordinates (origin bottom left, points).
enum LockScreenGeometry {
    // Both sides of the hole show the same scene, so a large, soft edge is a cross-fade.
    static let maskSize = CGSize(width: 420, height: 300)
    static let maskBottomInset: CGFloat = 24
    static let maskFeather: CGFloat = 90
    static let maskCornerRadius: CGFloat = 64
    // Used when the wallpaper cannot be replaced by our still (Aerial, dynamic, folders):
    // the hole shows the user's own picture, so keep it small with a short edge.
    static let tightMaskSize = CGSize(width: 280, height: 200)
    static let tightMaskFeather: CGFloat = 24
    static let tightMaskCornerRadius: CGFloat = 32

    /// The clear region at the bottom centre, where macOS draws the user picture and
    /// the password field. The mask edge is feathered about `maskFeather / 2` points
    /// to each side of this rectangle, so it is fully clear a little inside it.
    static func maskRect(in bounds: CGRect, blended: Bool = true) -> CGRect {
        let size = blended ? maskSize : tightMaskSize
        return CGRect(
            x: bounds.midX - size.width / 2, y: bounds.minY + maskBottomInset,
            width: size.width, height: size.height)
    }

    /// All holes of the overlay: the password area first, then one per other window.
    /// `blended` is false when our still is not the wallpaper: then the password hole is tight.
    static func holes(in bounds: CGRect, others: [CGRect], blended: Bool = true) -> [LockScreenHole] {
        [LockScreenHole(
            rect: maskRect(in: bounds, blended: blended),
            cornerRadius: blended ? maskCornerRadius : tightMaskCornerRadius,
            feather: blended ? maskFeather : tightMaskFeather)]
            + others.map {
                LockScreenHole(rect: $0, cornerRadius: LockScreenHoles.cornerRadius, feather: LockScreenHoles.feather)
            }
    }

    /// Alpha mask: opaque everywhere, clear inside every hole, with a soft edge
    /// `feather` points wide around each. Nil on failure.
    static func maskImage(size: CGSize, holes: [LockScreenHole], scale: CGFloat = 0.25) -> CGImage? {
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        let extent = CGRect(x: 0, y: 0, width: width, height: height)
        // One blur per feather width, then the groups are multiplied (white = keep, black = clear).
        var combined = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: extent)
        for feather in Set(holes.map(\.feather)).sorted() {
            guard let hard = hardMask(width: width, height: height, scale: scale, holes: holes.filter { $0.feather == feather })
            else { return nil }
            let blurred = CIImage(cgImage: hard).clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: feather * scale / 4])
                .cropped(to: extent)
            combined = blurred.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: combined])
        }
        // Luminance to alpha: alpha = gray, colour white.
        let toAlpha = combined.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ])
        return CIContext().createCGImage(toAlpha, from: extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    }

    private static func hardMask(width: Int, height: Int, scale: CGFloat, holes: [LockScreenHole]) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray: 0, alpha: 1)
        for hole in holes {
            let scaled = CGRect(
                x: hole.rect.minX * scale, y: hole.rect.minY * scale,
                width: hole.rect.width * scale, height: hole.rect.height * scale)
            let radius = min(hole.cornerRadius * scale, scaled.width / 2, scaled.height / 2)
            context.addPath(CGPath(roundedRect: scaled, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        return context.makeImage()
    }
}
