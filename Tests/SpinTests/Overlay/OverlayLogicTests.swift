import SwiftUI
import XCTest
@testable import Spin

private final class OverlayFakeHandler: PlaybackCommandHandler {
    var commands: [PlaybackCommand] = []
    func perform(_ command: PlaybackCommand) { commands.append(command) }
}

final class OverlayLogicTests: XCTestCase {
    private func track(duration: TimeInterval = 200) -> Track {
        Track(id: "t", title: "Song", artist: "Band", album: "Al", duration: duration, artworkURL: nil)
    }

    func testFormatTime() {
        XCTAssertEqual(OverlayLogic.formatTime(0), "0:00")
        XCTAssertEqual(OverlayLogic.formatTime(65.9), "1:05")
        XCTAssertEqual(OverlayLogic.formatTime(3599), "59:59")
        XCTAssertEqual(OverlayLogic.formatTime(3725), "1:02:05")
        XCTAssertEqual(OverlayLogic.formatTime(-3), "0:00")
        XCTAssertEqual(OverlayLogic.formatTime(.nan), "0:00")
    }

    func testLayoutAndTitles() {
        XCTAssertEqual(OverlayLogic.layout(transparent: true), .compact)
        XCTAssertEqual(OverlayLogic.layout(transparent: false), .standard)
        XCTAssertEqual(OverlayLogic.title(for: nil), "Nothing playing")
        XCTAssertEqual(OverlayLogic.title(for: track()), "Song")
        XCTAssertEqual(OverlayLogic.artist(for: nil), "")
    }

    func testNotes() {
        XCTAssertEqual(OverlayLogic.notes(permissionDenied: false, renderingPaused: false), [])
        XCTAssertEqual(OverlayLogic.notes(permissionDenied: true, renderingPaused: true), [.permission, .lowPower])
    }

    func testControlsWanted() {
        XCTAssertTrue(OverlayLogic.controlsWanted(isHovering: true, acceptsMouse: true))
        XCTAssertFalse(OverlayLogic.controlsWanted(isHovering: true, acceptsMouse: false))
        XCTAssertFalse(OverlayLogic.controlsWanted(isHovering: false, acceptsMouse: true))
    }

    func testProgressVisibility() {
        let now = Date()
        func snap(_ t: Track?) -> PlaybackSnapshot {
            PlaybackSnapshot(source: .spotify, status: .playing, track: t, position: 0, sampledAt: now)
        }
        XCTAssertFalse(OverlayLogic.showsProgress(snap(nil)))
        XCTAssertFalse(OverlayLogic.showsProgress(snap(track(duration: 0))))
        XCTAssertTrue(OverlayLogic.showsProgress(snap(track())))
    }

    func testPositionAdvancesWhilePlayingAndFreezesWhenPaused() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var s = PlaybackSnapshot(source: .spotify, status: .playing, track: track(), position: 50, sampledAt: t0)
        XCTAssertEqual(s.position(at: t0.addingTimeInterval(0.5)), 50.5, accuracy: 0.001)
        XCTAssertEqual(s.progress(at: t0.addingTimeInterval(50)), 0.5, accuracy: 0.001)
        s.status = .paused
        XCTAssertEqual(s.position(at: t0.addingTimeInterval(30)), 50, accuracy: 0.001)
    }

    func testPlayPauseSymbol() {
        XCTAssertEqual(OverlayLogic.playPauseSymbol(.playing), "pause.fill")
        XCTAssertEqual(OverlayLogic.playPauseSymbol(.paused), "play.fill")
        XCTAssertEqual(OverlayLogic.playPauseSymbol(.stopped), "play.fill")
    }

    func testButtonsSendCommands() {
        let handler = OverlayFakeHandler()
        let store = NowPlayingStore()
        store.commandHandler = handler
        // The overlay forwards each button to store.perform; mirror that wiring.
        let controls = OverlayHoverControls(status: .playing) { store.perform($0) }
        controls.perform(.previous); controls.perform(.playPause); controls.perform(.next)
        XCTAssertEqual(handler.commands, [.previous, .playPause, .next])
    }
}
