// PACKAGE: app-shell. App delegate: accessory policy, windows, no quit on last close.
import AppKit

final class SpinAppDelegate: NSObject, NSApplicationDelegate {
    let windowController = SpinWindowController()
    private let lockScreen = LockScreenCoordinator()
    private let cleanDesktop = CleanDesktopCoordinator()
    private var signalSources: [DispatchSourceSignal] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppEnvironment.shared.start()
        windowController.start()
        lockScreen.start()
        cleanDesktop.start()
        installSignalHandlers()
    }

    /// SIGTERM/SIGHUP skip applicationWillTerminate; restore the desktop before exiting.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.lockScreen.stop()
                self?.cleanDesktop.stop()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        lockScreen.stop()
        cleanDesktop.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
