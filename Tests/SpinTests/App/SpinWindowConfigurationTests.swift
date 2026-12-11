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

final class SpinRenderStateIdleTests: XCTestCase {
    private func decide(
        spinning: Bool, animating: Bool = false, transitioning: Bool = false, visible: Bool = true,
        lowPower: Bool = false, wallpaper: Bool = false, framing: Framing = .mid
    ) -> SpinRenderState {
        SpinRenderState.decide(
            policyPaused: false, windowVisible: visible, transitioning: transitioning, lowPower: lowPower,
            spinning: spinning, animating: animating, wallpaper: wallpaper, framing: framing)
    }

    func testProgressAloneIsNotAChange() {
        var a = SceneInput.placeholder
        var b = a
        b.progress = 0.5
        XCTAssertFalse(SpinRenderState.differsBeyondProgress(a, b))
        a.isSpinning = true
        XCTAssertTrue(SpinRenderState.differsBeyondProgress(a, b))
    }

    func testSpinningRenders() {
        XCTAssertFalse(decide(spinning: true).isPaused)
    }

    func testSettledIdlePauses() {
        XCTAssertTrue(decide(spinning: false).isPaused)
    }

    func testIdleInsideDeadlineRenders() {
        XCTAssertFalse(decide(spinning: false, animating: true).isPaused)
    }

    func testIdleDuringTransitionRenders() {
        XCTAssertFalse(decide(spinning: false, transitioning: true).isPaused)
    }

    func testHiddenStaysPausedEvenWhenAnimating() {
        XCTAssertTrue(decide(spinning: true, animating: true, visible: false).isPaused)
    }

    func testFramesPerSecond() {
        XCTAssertEqual(decide(spinning: true, wallpaper: true, framing: .wide).framesPerSecond, 30)
        XCTAssertEqual(decide(spinning: true, wallpaper: true, framing: .mid).framesPerSecond, 30)
        XCTAssertEqual(decide(spinning: true, wallpaper: true, framing: .close).framesPerSecond, 60)
        XCTAssertEqual(decide(spinning: true, animating: true, wallpaper: true, framing: .mid).framesPerSecond, 60)
        XCTAssertEqual(decide(spinning: true, wallpaper: false, framing: .mid).framesPerSecond, 60)
        XCTAssertEqual(decide(spinning: true, lowPower: true, wallpaper: false, framing: .close).framesPerSecond, 30)
        XCTAssertEqual(decide(spinning: true, animating: true, lowPower: true).framesPerSecond, 30)
    }
}

final class SpinCoverageTests: XCTestCase {
    private let area = CGRect(x: 0, y: 33, width: 1728, height: 1084)
    private func window(_ rect: CGRect, layer: Int = 0, alpha: Double = 1, pid: Int32 = 10) -> SpinCoverWindow {
        SpinCoverWindow(bounds: rect, layer: layer, alpha: alpha, ownerPID: pid)
    }

    func testNonRegularAppWindowDoesNotCover() {
        var overlay = window(area)
        overlay.ownerIsRegularApp = false
        XCTAssertFalse(SpinCoverage.isCovered(area: area, windows: [overlay], ownPID: 1))
    }

    func testMeasuredLayoutIsCovered() {
        XCTAssertTrue(SpinCoverage.isCovered(area: area, windows: [window(area)], ownPID: 1))
    }

    func testTwoHalvesAreCovered() {
        let left = CGRect(x: 0, y: 33, width: 864, height: 1084)
        let right = CGRect(x: 864, y: 33, width: 864, height: 1084)
        XCTAssertTrue(SpinCoverage.isCovered(area: area, windows: [window(left), window(right)], ownPID: 1))
    }

    func testEightyPercentIsNotCovered() {
        let part = CGRect(x: 0, y: 33, width: 1728 * 0.8, height: 1084)
        XCTAssertFalse(SpinCoverage.isCovered(area: area, windows: [window(part)], ownPID: 1))
    }

    func testTranslucentOtherLayerAndOwnWindowsDoNotCount() {
        XCTAssertFalse(SpinCoverage.isCovered(area: area, windows: [window(area, alpha: 0.5)], ownPID: 1))
        XCTAssertFalse(SpinCoverage.isCovered(area: area, windows: [window(area, layer: 3)], ownPID: 1))
        XCTAssertFalse(SpinCoverage.isCovered(area: area, windows: [window(area, pid: 1)], ownPID: 1))
    }

    func testEmptyListFailsOpen() {
        XCTAssertFalse(SpinCoverage.isCovered(area: area, windows: [], ownPID: 1))
        XCTAssertFalse(SpinCoverage.isCovered(area: .zero, windows: [window(area)], ownPID: 1))
    }

    func testCoveredNeedsTwoPollsAndClearsAtOnce() {
        var state = SpinCoverage.nextCoveredState(current: false, coveredPolls: 0, covered: true)
        XCTAssertFalse(state.state)
        state = SpinCoverage.nextCoveredState(current: state.state, coveredPolls: state.coveredPolls, covered: true)
        XCTAssertTrue(state.state)
        state = SpinCoverage.nextCoveredState(current: true, coveredPolls: 2, covered: false)
        XCTAssertFalse(state.state)
        XCTAssertEqual(state.coveredPolls, 0)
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
