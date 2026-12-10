// PACKAGE: app-shell. Clean Desktop (spec §9.8): hides the desktop icons and widgets
// while Wallpaper mode runs. This file holds the pure rules (desired state, the saved
// originals, the write diff) and the manager that drives a `DesktopSystem`. The real
// system side effects live in `CleanDesktopSystem.swift`, so tests use a fake.
import Foundation

/// One preference value: either not set at all, or a Bool. "Absent" must stay
/// different from `false`, because Finder treats a missing `CreateDesktop` as true.
enum DesktopPrefValue: Equatable {
    case absent
    case bool(Bool)

    fileprivate var stored: String {
        switch self {
        case .absent: return "absent"
        case .bool(let b): return b ? "true" : "false"
        }
    }

    fileprivate init?(stored: String) {
        switch stored {
        case "absent": self = .absent
        case "true": self = .bool(true)
        case "false": self = .bool(false)
        default: return nil
        }
    }
}

/// The three preferences Clean Desktop touches.
struct DesktopState: Equatable {
    /// com.apple.finder CreateDesktop
    var createDesktop: DesktopPrefValue
    /// com.apple.WindowManager StandardHideWidgets
    var standardHideWidgets: DesktopPrefValue
    /// com.apple.WindowManager StageManagerHideWidgets
    var stageManagerHideWidgets: DesktopPrefValue

    /// Icons hidden, widgets hidden.
    static let clean = DesktopState(
        createDesktop: .bool(false),
        standardHideWidgets: .bool(true),
        stageManagerHideWidgets: .bool(true))

    // Record format: "<createDesktop>|<standard>|<stageManager>", each absent/true/false.
    var encoded: String {
        [createDesktop, standardHideWidgets, stageManagerHideWidgets].map(\.stored).joined(separator: "|")
    }

    init(createDesktop: DesktopPrefValue, standardHideWidgets: DesktopPrefValue, stageManagerHideWidgets: DesktopPrefValue) {
        self.createDesktop = createDesktop
        self.standardHideWidgets = standardHideWidgets
        self.stageManagerHideWidgets = stageManagerHideWidgets
    }

    /// Nil when the text is not a valid record.
    init?(encoded: String) {
        let parts = encoded.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3,
              let a = DesktopPrefValue(stored: parts[0]),
              let b = DesktopPrefValue(stored: parts[1]),
              let c = DesktopPrefValue(stored: parts[2]) else { return nil }
        self.init(createDesktop: a, standardHideWidgets: b, stageManagerHideWidgets: c)
    }
}

/// What has to be written, and which process has to restart for it to show.
struct DesktopPlan: Equatable {
    var createDesktop: DesktopPrefValue?
    var standardHideWidgets: DesktopPrefValue?
    var stageManagerHideWidgets: DesktopPrefValue?

    var isEmpty: Bool { !restartsFinder && !restartsWindowManager }
    var restartsFinder: Bool { createDesktop != nil }
    var restartsWindowManager: Bool { standardHideWidgets != nil || stageManagerHideWidgets != nil }

    /// Only the keys whose value differs.
    static func diff(from current: DesktopState, to target: DesktopState) -> DesktopPlan {
        DesktopPlan(
            createDesktop: current.createDesktop == target.createDesktop ? nil : target.createDesktop,
            standardHideWidgets: current.standardHideWidgets == target.standardHideWidgets ? nil : target.standardHideWidgets,
            stageManagerHideWidgets: current.stageManagerHideWidgets == target.stageManagerHideWidgets ? nil : target.stageManagerHideWidgets)
    }
}

enum CleanDesktopLogic {
    /// The desktop is clean only in Wallpaper mode with the toggle on.
    static func shouldBeClean(mode: DisplayMode, enabled: Bool) -> Bool {
        enabled && mode == .wallpaper
    }
}

/// The side effects, behind a small protocol.
protocol DesktopSystem: AnyObject {
    func read() -> DesktopState
    /// Writes the given keys only.
    func write(_ plan: DesktopPlan)
    func restartFinder()
    func restartWindowManager()
}

/// Where the original values wait while a clean state is active.
protocol DesktopOriginalsStore: AnyObject {
    var saved: DesktopState? { get set }
}

final class UserDefaultsDesktopOriginals: DesktopOriginalsStore {
    static let key = "cleanDesktopOriginals"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var saved: DesktopState? {
        get { defaults.string(forKey: Self.key).flatMap(DesktopState.init(encoded:)) }
        set {
            if let newValue { defaults.set(newValue.encoded, forKey: Self.key) }
            else { defaults.removeObject(forKey: Self.key) }
        }
    }
}

/// Saves the originals once, applies or undoes the clean state, and restarts a process
/// only when a value it reads actually changed.
final class CleanDesktopManager {
    private let system: DesktopSystem
    private let originals: DesktopOriginalsStore

    init(system: DesktopSystem, originals: DesktopOriginalsStore) {
        self.system = system
        self.originals = originals
    }

    var hasSavedOriginals: Bool { originals.saved != nil }

    /// Moves the system to the clean state or back. Safe to call repeatedly.
    func reconcile(clean: Bool) {
        let current = system.read()
        let target: DesktopState
        if clean {
            // Never overwrite the saved originals while a clean state is active.
            if originals.saved == nil { originals.saved = current }
            target = .clean
        } else {
            guard let saved = originals.saved else { return }
            target = saved
        }
        let plan = DesktopPlan.diff(from: current, to: target)
        if !plan.isEmpty {
            system.write(plan)
            if plan.restartsFinder { system.restartFinder() }
            if plan.restartsWindowManager { system.restartWindowManager() }
        }
        if !clean { originals.saved = nil }
    }
}
