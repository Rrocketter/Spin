// CORE (owned by the architect). Do not edit in a package.
import Combine
import CoreGraphics
import Foundation

enum SceneKind: String, CaseIterable, Identifiable {
    case listeningRoom, afterHours, turntable

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .listeningRoom: return "Listening Room"
        case .afterHours: return "After Hours"
        case .turntable: return "Turntable"
        }
    }

    /// Wide / Mid / Close apply to the two rooms only.
    var supportsFraming: Bool { self != .turntable }

    /// The two rooms stop rendering in Low Power Mode (spec §11).
    var pausesInLowPowerMode: Bool { self != .turntable }
}

enum Framing: String, CaseIterable, Identifiable {
    case wide, mid, close

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wide: return "Wide"
        case .mid: return "Mid"
        case .close: return "Close"
        }
    }
}

/// Window size used by transparent mode (spec §9.3). Points, 3:2.
enum DisplaySize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var windowSize: CGSize {
        switch self {
        case .small: return CGSize(width: 390, height: 260)
        case .medium: return CGSize(width: 570, height: 380)
        case .large: return CGSize(width: 840, height: 560)
        }
    }
}

/// The three ways Spin appears, mapped onto `transparent` and `pinToDesktop`
/// (spec §9.1). The pinned transparent window counts as `.floating`.
enum DisplayMode: String, CaseIterable, Identifiable {
    case wallpaper, window, floating

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wallpaper: return "Wallpaper"
        case .window: return "Window"
        case .floating: return "Floating"
        }
    }

    init(transparent: Bool, pinToDesktop: Bool) {
        self = transparent ? .floating : (pinToDesktop ? .wallpaper : .window)
    }

    var transparent: Bool { self == .floating }
}

/// Which player feeds Spin (spec §5.7). Auto follows whichever app is playing.
enum MusicSourceSetting: String, CaseIterable, Identifiable {
    case auto, spotify, appleMusic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        }
    }
}

/// UserDefaults keys. `AppSettings` is the only writer.
enum SettingsKey {
    static let scene = "scene"
    static let framing = "framing"
    static let transparent = "transparent"
    static let displaySize = "displaySize"
    static let pinToDesktop = "pinToDesktop"
    static let hideArtWhenPaused = "hideArtWhenPaused"
    /// Set once the one-time "wallpaper is the default" migration has run.
    static let wallpaperDefaultMigrated = "wallpaperDefaultMigrated"
    /// Old on/off toggle of the wallpaper still. Read once to migrate to `liveLockScreen`.
    static let legacyLockScreenEnabled = "lockScreenEnabled"
    /// Old four-way mode (off, card, auto, full). Read once, then removed.
    static let legacyLockScreenMode = "lockScreenMode"
    /// Old battery threshold of Auto mode. Removed.
    static let legacyLockScreenBatteryThreshold = "lockScreenBatteryThreshold"
    static let liveLockScreen = "liveLockScreen"
    /// Hide desktop icons and widgets in Wallpaper mode (spec §9.8). Default on.
    static let cleanDesktop = "cleanDesktop"
    /// "auto", "spotify" or "appleMusic" (spec §5.7). Default auto.
    static let musicSource = "musicSource"
    /// Written by the playback package: album keys of the recents stack.
    static let recentCoverIDs = "recentCoverIDs"
}

/// Persisted user settings. Main thread only. Bind from SwiftUI with
/// `@EnvironmentObject var settings: AppSettings` and `$settings.scene`.
/// Launch at login is not stored here: `SMAppService.mainApp.status` is the truth.
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var scene: SceneKind { didSet { defaults.set(scene.rawValue, forKey: SettingsKey.scene) } }
    @Published var framing: Framing { didSet { defaults.set(framing.rawValue, forKey: SettingsKey.framing) } }
    /// Transparent mode: the turntable rig alone, no backdrop, clear window.
    @Published var transparent: Bool { didSet { defaults.set(transparent, forKey: SettingsKey.transparent) } }
    @Published var displaySize: DisplaySize { didSet { defaults.set(displaySize.rawValue, forKey: SettingsKey.displaySize) } }
    /// Borderless desktop-level window instead of a normal window (spec §9).
    @Published var pinToDesktop: Bool { didSet { defaults.set(pinToDesktop, forKey: SettingsKey.pinToDesktop) } }
    @Published var hideArtWhenPaused: Bool { didSet { defaults.set(hideArtWhenPaused, forKey: SettingsKey.hideArtWhenPaused) } }

    /// Hide desktop icons and widgets while Wallpaper mode runs (spec §9.8).
    @Published var cleanDesktop: Bool { didSet { defaults.set(cleanDesktop, forKey: SettingsKey.cleanDesktop) } }

    /// Which player feeds Spin (spec §5.7).
    @Published var musicSource: MusicSourceSetting { didSet { defaults.set(musicSource.rawValue, forKey: SettingsKey.musicSource) } }

    /// Live overlay on the lock screen (spec §9.7).
    @Published var lockScreenEnabled: Bool { didSet { defaults.set(lockScreenEnabled, forKey: SettingsKey.liveLockScreen) } }

    /// The Live Lock Screen toggle. A stored value wins. Otherwise the old mode maps
    /// off to off and anything else to on, then the old toggle (false is off). Default on.
    static func migrateLockScreen(_ defaults: UserDefaults) -> Bool {
        let enabled: Bool
        if let stored = defaults.object(forKey: SettingsKey.liveLockScreen) as? Bool {
            enabled = stored
        } else if let mode = defaults.string(forKey: SettingsKey.legacyLockScreenMode) {
            enabled = mode != "off"
        } else {
            enabled = (defaults.object(forKey: SettingsKey.legacyLockScreenEnabled) as? Bool) != false
        }
        defaults.set(enabled, forKey: SettingsKey.liveLockScreen)
        defaults.removeObject(forKey: SettingsKey.legacyLockScreenMode)
        defaults.removeObject(forKey: SettingsKey.legacyLockScreenBatteryThreshold)
        return enabled
    }

    /// Wallpaper became the default mode. Runs once for new and existing installs.
    static func migrateToWallpaperDefault(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: SettingsKey.wallpaperDefaultMigrated) else { return }
        defaults.set(true, forKey: SettingsKey.pinToDesktop)
        defaults.set(false, forKey: SettingsKey.transparent)
        defaults.set(true, forKey: SettingsKey.wallpaperDefaultMigrated)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrateToWallpaperDefault(defaults)
        scene = defaults.string(forKey: SettingsKey.scene).flatMap(SceneKind.init(rawValue:)) ?? .listeningRoom
        framing = defaults.string(forKey: SettingsKey.framing).flatMap(Framing.init(rawValue:)) ?? .mid
        transparent = defaults.bool(forKey: SettingsKey.transparent)
        displaySize = defaults.string(forKey: SettingsKey.displaySize).flatMap(DisplaySize.init(rawValue:)) ?? .medium
        pinToDesktop = defaults.bool(forKey: SettingsKey.pinToDesktop)
        hideArtWhenPaused = defaults.bool(forKey: SettingsKey.hideArtWhenPaused)
        lockScreenEnabled = Self.migrateLockScreen(defaults)
        cleanDesktop = (defaults.object(forKey: SettingsKey.cleanDesktop) as? Bool) ?? true
        musicSource = defaults.string(forKey: SettingsKey.musicSource).flatMap(MusicSourceSetting.init(rawValue:)) ?? .auto
    }

    var displayMode: DisplayMode {
        get { DisplayMode(transparent: transparent, pinToDesktop: pinToDesktop) }
        set {
            guard newValue != displayMode else { return }
            // Floating starts unpinned; the pin toggle then applies to it alone.
            let pin = newValue == .wallpaper
            if transparent != newValue.transparent { transparent = newValue.transparent }
            if pinToDesktop != pin { pinToDesktop = pin }
        }
    }

    /// The scene actually shown. Transparent mode always shows the turntable.
    var effectiveScene: SceneKind { transparent ? .turntable : scene }

    /// The framing actually used. Scenes without framings always get `.mid`.
    var effectiveFraming: Framing { effectiveScene.supportsFraming ? framing : .mid }

    /// Picking a scene from the menu leaves transparent mode (spec §10).
    func select(scene newScene: SceneKind) {
        if transparent { transparent = false }
        if scene != newScene { scene = newScene }
    }
}
