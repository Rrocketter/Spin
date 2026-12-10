// PACKAGE: app-shell. App delegate: accessory policy, windows, no quit on last close.
import AppKit

final class SpinAppDelegate: NSObject, NSApplicationDelegate {
    let windowController = SpinWindowController()
    private let lockScreen = LockScreenCoordinator()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppEnvironment.shared.start()
        windowController.start()
        lockScreen.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        lockScreen.restoreOriginals()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
