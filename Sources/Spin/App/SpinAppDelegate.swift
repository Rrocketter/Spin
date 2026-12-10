// PACKAGE: app-shell. App delegate: accessory policy, windows, no quit on last close.
import AppKit

final class SpinAppDelegate: NSObject, NSApplicationDelegate {
    let windowController = SpinWindowController()
    private let lockScreen = LockScreenCoordinator()
    private let cleanDesktop = CleanDesktopCoordinator()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppEnvironment.shared.start()
        windowController.start()
        lockScreen.start()
        cleanDesktop.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        lockScreen.stop()
        cleanDesktop.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
