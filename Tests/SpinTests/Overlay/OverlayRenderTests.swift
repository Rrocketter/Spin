import AppKit
import SwiftUI
import XCTest
@testable import Spin

/// Offscreen renders. PNGs are written only when OVERLAY_RENDER_DIR is set.
final class OverlayRenderTests: XCTestCase {
    private func render(transparent: Bool, size: CGSize, playing: Bool, title: String,
                        hasTrack: Bool, denied: Bool, lowPower: Bool, hover: Bool,
                        bright: Bool, name: String) throws {
        let suite = UserDefaults(suiteName: "overlay-render-\(UUID().uuidString)")!
        let settings = AppSettings(defaults: suite)
        settings.transparent = transparent
        if lowPower && !transparent { settings.scene = .listeningRoom }
        let store = NowPlayingStore()
        let track = Track(id: "x", title: title, artist: "An Artist With A Fairly Long Name",
                          album: "A", duration: 245, artworkURL: nil)
        store.update(PlaybackSnapshot(source: .spotify, status: playing ? .playing : .paused,
                                      track: hasTrack ? track : nil, position: 83, sampledAt: Date()))
        store.setPermissionDenied(denied)
        let power = PowerMonitor()
        let interaction = InteractionState()
        interaction.isHovering = hover
        let view = ZStack {
            (bright ? Color(red: 0.95, green: 0.92, blue: 0.82) : Color(red: 0.05, green: 0.05, blue: 0.1))
            NowPlayingOverlay()
        }
        .frame(width: size.width, height: size.height)
        .environmentObject(store).environmentObject(settings)
        .environmentObject(power).environmentObject(interaction)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return XCTFail("rep") }
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertGreaterThan(rep.pixelsWide, 0)
        if let dir = ProcessInfo.processInfo.environment["OVERLAY_RENDER_DIR"],
           let png = rep.representation(using: .png, properties: [:]) {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    func testRenderMatrix() throws {
        let sizes: [(String, CGSize)] = [("s", CGSize(width: 390, height: 260)),
                                         ("m", CGSize(width: 570, height: 380)),
                                         ("l", CGSize(width: 840, height: 560))]
        let long = "A Very Long Track Title That Should Truncate With An Ellipsis Somewhere"
        for (tag, size) in sizes {
            for transparent in [false, true] {
                let mode = transparent ? "compact" : "standard"
                try render(transparent: transparent, size: size, playing: true, title: "Short Title",
                           hasTrack: true, denied: false, lowPower: false, hover: true, bright: true,
                           name: "\(mode)-\(tag)-hover-bright")
                try render(transparent: transparent, size: size, playing: false, title: long,
                           hasTrack: true, denied: true, lowPower: true, hover: false, bright: false,
                           name: "\(mode)-\(tag)-long-notes-dark")
                try render(transparent: transparent, size: size, playing: false, title: "",
                           hasTrack: false, denied: false, lowPower: false, hover: false, bright: false,
                           name: "\(mode)-\(tag)-empty-dark")
            }
        }
    }
}
