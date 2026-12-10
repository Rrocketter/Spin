// PACKAGE: app-shell. App delegate: accessory policy, windows, no quit on last close.
import AppKit

final class SpinAppDelegate: NSObject, NSApplicationDelegate {
    let windowController = SpinWindowController()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppEnvironment.shared.start()
        windowController.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
