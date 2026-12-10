// PACKAGE: app-shell. Launch at login through SMAppService.mainApp (spec §10.3).
import AppKit
import Combine
import ServiceManagement

final class AppLaunchAtLogin: ObservableObject {
    static let shared = AppLaunchAtLogin()

    enum Action: Equatable {
        case register, unregister, openLoginItemsSettings, nothing
    }

    /// Pure decision for the toggle, so it can be tested.
    static func action(turnOn: Bool, status: SMAppService.Status) -> Action {
        if turnOn {
            switch status {
            case .enabled: return .nothing
            case .requiresApproval: return .openLoginItemsSettings
            default: return .register
            }
        }
        switch status {
        case .enabled, .requiresApproval: return .unregister
        default: return .nothing
        }
    }

    @Published private(set) var status: SMAppService.Status = .notRegistered

    /// Login items only work from a bundled app.
    var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }
    var isEnabled: Bool { isAvailable && SMAppService.mainApp.status == .enabled }

    private init() {
        refresh()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        guard isAvailable else { return }
        let value = SMAppService.mainApp.status
        if value != status { status = value }
    }

    func setEnabled(_ enabled: Bool) {
        guard isAvailable else { return }
        let service = SMAppService.mainApp
        switch Self.action(turnOn: enabled, status: service.status) {
        case .register:
            do { try service.register() } catch { show(error) }
            if enabled, service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        case .unregister:
            do { try service.unregister() } catch { show(error) }
        case .openLoginItemsSettings:
            SMAppService.openSystemSettingsLoginItems()
        case .nothing:
            break
        }
        refresh()
    }

    private func show(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could not change Launch at Login"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
