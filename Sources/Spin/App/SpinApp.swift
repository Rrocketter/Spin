// PACKAGE: app-shell. Keep the type name `SpinApp` (no `@main`, see main.swift).
import AppKit
import SwiftUI

struct SpinApp: App {
    @NSApplicationDelegateAdaptor(SpinAppDelegate.self) private var delegate
    private let environment = AppEnvironment.shared

    init() {
        // No Dock icon, even when run unbundled.
        NSApplication.shared.setActivationPolicy(.accessory)
        AppEnvironment.shared.start()
    }

    var body: some Scene {
        MenuBarExtra {
            SpinMenuContent(
                settings: environment.settings,
                store: environment.store,
                power: environment.power,
                launch: AppLaunchAtLogin.shared,
                showWindow: { delegate.windowController.showWindow() })
        } label: {
            Image(systemName: "record.circle")
        }
        .menuBarExtraStyle(.menu)
    }
}
