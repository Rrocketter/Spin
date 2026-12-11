// PACKAGE: app-shell. The real `DesktopSystem` (CFPreferences, killall) and the
// coordinator that follows the settings with a debounce (spec §9.8). Main thread only.
import AppKit
import Combine
import Foundation
import os

final class SystemDesktopBackend: DesktopSystem {
    private static let finder = "com.apple.finder" as CFString
    private static let windowManager = "com.apple.WindowManager" as CFString
    private let log = Logger(subsystem: "com.local.spin", category: "cleandesktop")

    private static let keys: [(domain: CFString, key: String, path: KeyPath<DesktopState, DesktopPrefValue>)] = [
        (finder, "CreateDesktop", \.createDesktop),
        (windowManager, "StandardHideWidgets", \.standardHideWidgets),
        (windowManager, "StageManagerHideWidgets", \.stageManagerHideWidgets),
    ]

    func read() -> DesktopState {
        CFPreferencesAppSynchronize(Self.finder)
        CFPreferencesAppSynchronize(Self.windowManager)
        func value(_ domain: CFString, _ key: String) -> DesktopPrefValue {
            guard let raw = CFPreferencesCopyAppValue(key as CFString, domain) else { return .absent }
            if let n = raw as? NSNumber { return .bool(n.boolValue) }
            return .absent
        }
        return DesktopState(
            createDesktop: value(Self.finder, "CreateDesktop"),
            standardHideWidgets: value(Self.windowManager, "StandardHideWidgets"),
            stageManagerHideWidgets: value(Self.windowManager, "StageManagerHideWidgets"))
    }

    func write(_ plan: DesktopPlan) {
        let items: [(CFString, String, DesktopPrefValue?)] = [
            (Self.finder, "CreateDesktop", plan.createDesktop),
            (Self.windowManager, "StandardHideWidgets", plan.standardHideWidgets),
            (Self.windowManager, "StageManagerHideWidgets", plan.stageManagerHideWidgets),
        ]
        for (domain, key, value) in items {
            guard let value else { continue }
            switch value {
            case .absent: CFPreferencesSetAppValue(key as CFString, nil, domain)
            case .bool(let b): CFPreferencesSetAppValue(key as CFString, b as CFBoolean, domain)
            }
            if !CFPreferencesAppSynchronize(domain) || readOne(domain, key) != value {
                log.error("CFPreferences write failed for \(key, privacy: .public), using defaults")
                writeWithDefaults(domain: domain as String, key: key, value: value)
            }
        }
    }

    private func readOne(_ domain: CFString, _ key: String) -> DesktopPrefValue {
        guard let raw = CFPreferencesCopyAppValue(key as CFString, domain) as? NSNumber else { return .absent }
        return .bool(raw.boolValue)
    }

    private func writeWithDefaults(domain: String, key: String, value: DesktopPrefValue) {
        switch value {
        case .absent: run("/usr/bin/defaults", ["delete", domain, key])
        case .bool(let b): run("/usr/bin/defaults", ["write", domain, key, "-bool", b ? "true" : "false"])
        }
    }

    // launchd relaunches both processes. WindowManager is restarted because it is not
    // known to re-read these keys while running.
    func restartFinder() { run("/usr/bin/killall", ["Finder"]) }
    func restartWindowManager() { run("/usr/bin/killall", ["WindowManager"]) }

    private func run(_ path: String, _ arguments: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            log.error("could not run \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Follows the settings. Mode flips are debounced so Finder is not restarted again and again.
final class CleanDesktopCoordinator {
    static let debounce: TimeInterval = 1

    private let env = AppEnvironment.shared
    private let manager: CleanDesktopManager
    private var cancellables = Set<AnyCancellable>()
    private var pending: DispatchWorkItem?
    private var applied: Bool?

    init(manager: CleanDesktopManager = CleanDesktopManager(
        system: SystemDesktopBackend(), originals: UserDefaultsDesktopOriginals())) {
        self.manager = manager
    }

    private var wanted: Bool {
        CleanDesktopLogic.shouldBeClean(mode: env.settings.displayMode, enabled: env.settings.cleanDesktop)
    }

    func start() {
        // At launch: apply, or crash recovery (a saved record while clean should not be active).
        if wanted || manager.hasSavedOriginals { apply(wanted) } else { applied = false }
        env.settingsChanges
            .sink { [weak self] in self?.settingsChanged() }
            .store(in: &cancellables)
    }

    /// Quit: put the user's values back at once.
    func stop() {
        pending?.cancel()
        cancellables.removeAll()
        manager.reconcile(clean: false)
        applied = false
    }

    private func settingsChanged() {
        let want = wanted
        pending?.cancel()
        pending = nil
        guard want != applied else { return }
        let item = DispatchWorkItem { [weak self] in self?.apply(want) }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounce, execute: item)
    }

    private func apply(_ clean: Bool) {
        manager.reconcile(clean: clean)
        applied = clean
    }
}
