// PACKAGE: app-shell. Pure rules for the live lock screen overlay (spec §9.7):
// the mode setting, which layout to show, the frame geometry, and the leftover
// bookkeeping that lets us put the user's own wallpaper back after an older
// version that set a still. No AppKit side effects, so tests reach it.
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

/// Where the old wallpaper stills were written. Only used to clean them up.
enum LockScreenFiles {
    static let prefix = "spin-"

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Spin/LockScreen", isDirectory: true)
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

/// The lock screen setting (spec §9.7).
enum LockScreenMode: String, CaseIterable, Identifiable {
    case off, card, auto, full

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return "Off"
        case .card: return "Card only"
        case .auto: return "Auto (Full screen when charging)"
        case .full: return "Full screen always"
        }
    }
}

enum LockScreenLayout: Equatable { case card, full }

/// What the layout rule needs to know about power.
struct LockScreenPower: Equatable {
    var onACPower: Bool
    /// 0...100, or nil on a Mac without an internal battery.
    var batteryPercent: Int?
    var lowPowerMode: Bool
}

enum LockScreenPolicy {
    static let thresholds = [25, 50, 75, 100]
    static let defaultThreshold = 50

    /// The layout to show, or nil when the overlay is off. Auto gives the full
    /// screen layout on AC power with enough charge and Low Power Mode off.
    /// A Mac with no battery on AC power counts as charged.
    static func layout(mode: LockScreenMode, power: LockScreenPower, threshold: Int) -> LockScreenLayout? {
        switch mode {
        case .off: return nil
        case .card: return .card
        case .full: return .full
        case .auto:
            let charged = power.batteryPercent.map { $0 >= threshold } ?? true
            return power.onACPower && charged && !power.lowPowerMode ? .full : .card
        }
    }
}

/// Frames in the overlay window's own coordinates (origin bottom left, points).
enum LockScreenGeometry {
    static let cardSize = CGSize(width: 520, height: 300)
    /// Distance of the card centre from the top edge, as a fraction of the screen height.
    static let cardCentreFromTop: CGFloat = 0.58
    static let maskSize = CGSize(width: 360, height: 260)
    static let maskBottomInset: CGFloat = 40
    static let maskFeather: CGFloat = 40
    static let maskCornerRadius: CGFloat = 44
    /// The top part of the full screen layout that is darkened for the clock.
    static let topShadeFraction: CGFloat = 0.25

    /// The card, centred horizontally, in `bounds`.
    static func cardFrame(in bounds: CGRect) -> CGRect {
        let centreY = bounds.maxY - bounds.height * cardCentreFromTop
        return CGRect(
            x: bounds.midX - cardSize.width / 2, y: centreY - cardSize.height / 2,
            width: cardSize.width, height: cardSize.height)
    }

    /// The clear region at the bottom centre, where macOS draws the user picture and
    /// the password field. The mask edge is feathered about `maskFeather / 2` points
    /// to each side of this rectangle, so it is fully clear a little inside it.
    static func maskRect(in bounds: CGRect) -> CGRect {
        CGRect(
            x: bounds.midX - maskSize.width / 2, y: bounds.minY + maskBottomInset,
            width: maskSize.width, height: maskSize.height)
    }

    /// Alpha mask for the full screen layout: opaque everywhere, clear inside
    /// `maskRect`, with a soft edge `maskFeather` points wide around it. Nil on failure.
    static func maskImage(size: CGSize, scale: CGFloat = 0.25) -> CGImage? {
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        let space = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        // White = keep, black = clear. The gray image is turned into alpha below.
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let hole = maskRect(in: CGRect(origin: .zero, size: size))
        let scaled = CGRect(x: hole.minX * scale, y: hole.minY * scale, width: hole.width * scale, height: hole.height * scale)
        context.setFillColor(gray: 0, alpha: 1)
        context.addPath(CGPath(
            roundedRect: scaled, cornerWidth: maskCornerRadius * scale, cornerHeight: maskCornerRadius * scale, transform: nil))
        context.fillPath()
        guard let hard = context.makeImage() else { return nil }

        let extent = CGRect(x: 0, y: 0, width: width, height: height)
        let blurred = CIImage(cgImage: hard).clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: maskFeather * scale / 4])
            .cropped(to: extent)
        // Luminance to alpha: alpha = gray, colour white.
        let toAlpha = blurred.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ])
        return CIContext().createCGImage(toAlpha, from: extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    }
}
