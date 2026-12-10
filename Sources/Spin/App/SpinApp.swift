// PACKAGE: app-shell. STUB: keep the type name `SpinApp` (no `@main`, see main.swift).
// TODO(app-shell): window, scene host, menu bar, launch at login, power handling (spec §9, §10, §11).
import AppKit
import SwiftUI

struct SpinApp: App {
    private let environment = AppEnvironment.shared

    init() {
        environment.start()
    }

    var body: some Scene {
        MenuBarExtra("Spin", systemImage: "record.circle") {
            Text(environment.settings.effectiveScene.displayName)
            Divider()
            Button("Quit Spin") { NSApplication.shared.terminate(nil) }
        }
    }
}
