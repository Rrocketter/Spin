import CoreGraphics
import ServiceManagement
import XCTest
@testable import Spin

final class SpinWindowConfigurationTests: XCTestCase {
    func testFourModes() {
        let normal = SpinWindowConfiguration.make(transparent: false, pinToDesktop: false)
        XCTAssertEqual(normal.style, .normal)
        XCTAssertEqual(normal.level, .normal)
        XCTAssertTrue(normal.acceptsMouse)
        XCTAssertFalse(normal.isBorderless)
        XCTAssertFalse(normal.joinsAllSpaces)

        let wallpaper = SpinWindowConfiguration.make(transparent: false, pinToDesktop: true)
        XCTAssertEqual(wallpaper.style, .wallpaper)
        XCTAssertEqual(wallpaper.level, .belowDesktopIcons)
        XCTAssertFalse(wallpaper.acceptsMouse)
        XCTAssertTrue(wallpaper.joinsAllSpaces)
        XCTAssertTrue(wallpaper.isBorderless)

        let floating = SpinWindowConfiguration.make(transparent: true, pinToDesktop: false)
        XCTAssertEqual(floating.style, .floating)
        XCTAssertEqual(floating.level, .normal)
        XCTAssertTrue(floating.acceptsMouse)
        XCTAssertTrue(floating.isTransparent)
        XCTAssertFalse(floating.hasShadow)
        XCTAssertTrue(floating.isMovableByBackground)
        XCTAssertFalse(floating.joinsAllSpaces)

        let pinned = SpinWindowConfiguration.make(transparent: true, pinToDesktop: true)
        XCTAssertEqual(pinned.style, .floating)
        XCTAssertEqual(pinned.level, .aboveDesktopIcons)
        XCTAssertTrue(pinned.acceptsMouse)
        XCTAssertTrue(pinned.joinsAllSpaces)
    }

    func testOnlyWallpaperIgnoresMouse() {
        for t in [false, true] {
            for p in [false, true] {
                let c = SpinWindowConfiguration.make(transparent: t, pinToDesktop: p)
                XCTAssertEqual(c.acceptsMouse, !( !t && p))
            }
        }
    }

    func testLevelOrdering() {
        let below = SpinWindowController.level(for: .belowDesktopIcons).rawValue
        let above = SpinWindowController.level(for: .aboveDesktopIcons).rawValue
        XCTAssertLessThan(below, above)
        XCTAssertEqual(above - below, SpinWindowController.useDesktopWindowFallback ? above - below : 2)
    }

    func testDefaultFloatingFrameIsBottomRightWithMargin() {
        let visible = CGRect(x: 0, y: 30, width: 1440, height: 800)
        let frame = SpinWindowGeometry.defaultFloatingFrame(size: CGSize(width: 570, height: 380), visibleFrame: visible)
        XCTAssertEqual(frame.maxX, 1440 - 40)
        XCTAssertEqual(frame.minY, 30 + 40)
    }

    func testResizeKeepsCentre() {
        let frame = CGRect(x: 100, y: 200, width: 390, height: 260)
        let bigger = SpinWindowGeometry.resized(frame, to: CGSize(width: 840, height: 560))
        XCTAssertEqual(bigger.midX, frame.midX)
        XCTAssertEqual(bigger.midY, frame.midY)
        XCTAssertEqual(bigger.size, CGSize(width: 840, height: 560))
    }

    func testFrameStaysInsideBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let frame = SpinWindowGeometry.frame(size: CGSize(width: 400, height: 300), center: CGPoint(x: 990, y: 5), within: bounds)
        XCTAssertEqual(frame.maxX, 1000)
        XCTAssertEqual(frame.minY, 0)
    }

    func testOverlayInsetsFromScreenAndVisibleFrame() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 70, width: 1512, height: 880)
        let insets = SpinWindowGeometry.overlayInsets(screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(insets, SpinWindowGeometry.Insets(top: 32, left: 0, bottom: 70, right: 0))
        XCTAssertEqual(SpinWindowGeometry.overlayInsets(screenFrame: screen, visibleFrame: screen), .zero)
    }
}

final class SpinRenderStateTests: XCTestCase {
    func testRunningAtSixtyOrThirty() {
        let normal = SpinRenderState.decide(policyPaused: false, windowVisible: true, transitioning: false, lowPower: false)
        XCTAssertFalse(normal.isPaused)
        XCTAssertEqual(normal.framesPerSecond, 60)
        let low = SpinRenderState.decide(policyPaused: false, windowVisible: true, transitioning: false, lowPower: true)
        XCTAssertFalse(low.isPaused)
        XCTAssertEqual(low.framesPerSecond, 30)
    }

    func testPausedByPolicyOrOcclusion() {
        XCTAssertTrue(SpinRenderState.decide(policyPaused: true, windowVisible: true, transitioning: false, lowPower: true).isPaused)
        XCTAssertTrue(SpinRenderState.decide(policyPaused: false, windowVisible: false, transitioning: false, lowPower: false).isPaused)
    }

    func testTransitionNeedsFrames() {
        XCTAssertFalse(SpinRenderState.decide(policyPaused: true, windowVisible: true, transitioning: true, lowPower: true).isPaused)
    }

    func testAnimateAndTickAndRedraw() {
        let running = SpinRenderState(isPaused: false, framesPerSecond: 60)
        let paused = SpinRenderState(isPaused: true, framesPerSecond: 30)
        XCTAssertTrue(SpinRenderState.shouldAnimateApply(policyPaused: false))
        XCTAssertFalse(SpinRenderState.shouldAnimateApply(policyPaused: true))
        XCTAssertTrue(SpinRenderState.shouldTickProgress(isPlaying: true, state: running))
        XCTAssertFalse(SpinRenderState.shouldTickProgress(isPlaying: false, state: running))
        XCTAssertFalse(SpinRenderState.shouldTickProgress(isPlaying: true, state: paused))
        XCTAssertTrue(SpinRenderState.needsStillRedraw(policyPaused: true, state: paused))
        XCTAssertFalse(SpinRenderState.needsStillRedraw(policyPaused: false, state: running))
    }
}

final class AppLaunchAtLoginTests: XCTestCase {
    func testActions() {
        XCTAssertEqual(AppLaunchAtLogin.action(turnOn: true, status: .notRegistered), .register)
        XCTAssertEqual(AppLaunchAtLogin.action(turnOn: true, status: .enabled), .nothing)
        XCTAssertEqual(AppLaunchAtLogin.action(turnOn: true, status: .requiresApproval), .openLoginItemsSettings)
        XCTAssertEqual(AppLaunchAtLogin.action(turnOn: false, status: .enabled), .unregister)
        XCTAssertEqual(AppLaunchAtLogin.action(turnOn: false, status: .notRegistered), .nothing)
    }
}
