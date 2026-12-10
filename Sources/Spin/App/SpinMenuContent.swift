// PACKAGE: app-shell. Menu bar menu (spec §10.1).
import AppKit
import SwiftUI

struct SpinMenuContent: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: NowPlayingStore
    @ObservedObject var power: PowerMonitor
    @ObservedObject var launch: AppLaunchAtLogin
    let showWindow: () -> Void

    var body: some View {
        Text(nowPlayingLine)
            .disabled(true)

        Divider()

        Button(store.snapshot.isPlaying ? "Pause" : "Play") { store.perform(.playPause) }
        Button("Next") { store.perform(.next) }
        Button("Previous") { store.perform(.previous) }

        Divider()

        ForEach(SceneKind.allCases) { kind in
            Toggle(kind.displayName, isOn: Binding(
                get: { !settings.transparent && settings.scene == kind },
                set: { _ in settings.select(scene: kind) }))
        }

        Menu("Framing") {
            ForEach(Framing.allCases) { framing in
                Toggle(framing.displayName, isOn: Binding(
                    get: { settings.framing == framing },
                    set: { _ in settings.framing = framing }))
            }
        }
        .disabled(!settings.effectiveScene.supportsFraming)

        Divider()

        Menu("Display") {
            ForEach(DisplayMode.allCases) { mode in
                Toggle(mode.displayName, isOn: Binding(
                    get: { settings.displayMode == mode },
                    set: { _ in settings.displayMode = mode }))
            }
        }
        Menu("Size") {
            ForEach(DisplaySize.allCases) { size in
                Toggle(size.displayName, isOn: Binding(
                    get: { settings.displaySize == size },
                    set: { _ in settings.displaySize = size }))
            }
        }
        .disabled(!settings.transparent)

        Toggle("Pin Floating to Desktop", isOn: $settings.pinToDesktop)
            .disabled(settings.displayMode != .floating)
        Toggle("Hide Artwork When Paused", isOn: $settings.hideArtWhenPaused)
        Menu("Lock Screen") {
            ForEach(LockScreenMode.allCases) { mode in
                Toggle(mode.displayName, isOn: Binding(
                    get: { settings.lockScreenMode == mode },
                    set: { _ in settings.lockScreenMode = mode }))
            }
            if settings.lockScreenMode == .auto {
                Divider()
                Menu("Full screen from") {
                    ForEach(LockScreenPolicy.thresholds, id: \.self) { percent in
                        Toggle("\(percent)%", isOn: Binding(
                            get: { settings.lockScreenBatteryThreshold == percent },
                            set: { _ in settings.lockScreenBatteryThreshold = percent }))
                    }
                }
            }
        }

        if power.isLowPower && settings.effectiveScene.pausesInLowPowerMode {
            Divider()
            Text("Rendering paused in Low Power Mode").disabled(true)
        }
        if store.permissionDenied {
            Divider()
            Button("Allow Spotify Access\u{2026}") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
            }
        }

        Divider()

        Toggle("Launch at Login", isOn: Binding(
            get: { launch.isEnabled },
            set: { launch.setEnabled($0) }))
            .disabled(!launch.isAvailable)
            .onAppear { launch.refresh() }

        Button("Show Window") { showWindow() }

        Divider()

        Button("Quit Spin") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var nowPlayingLine: String {
        if let track = store.snapshot.track {
            return "\(track.title) \u{00B7} \(track.artist)"
        }
        return "Nothing playing"
    }
}
