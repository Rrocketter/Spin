// PACKAGE: app-shell. Pure rules for the four window modes (spec §9.1) and for
// the render state (spec §9.6). No AppKit objects here, so tests can reach it.
import CoreGraphics
import Foundation

/// What kind of window a (transparent, pinToDesktop) pair needs.
struct SpinWindowConfiguration: Equatable {
    enum Style: Equatable {
        /// Titled, resizable, closable window.
        case normal
        /// Borderless, covers the main screen, below the desktop icons.
        case wallpaper
        /// Borderless, clear, draggable, sized by `DisplaySize`.
        case floating
    }

    enum Level: Equatable {
        case normal
        case belowDesktopIcons
        case aboveDesktopIcons
    }

    var style: Style
    var level: Level
    var isTransparent: Bool
    var isBorderless: Bool
    var joinsAllSpaces: Bool
    var acceptsMouse: Bool
    var hasShadow: Bool
    var isMovableByBackground: Bool

    static func make(transparent: Bool, pinToDesktop: Bool) -> SpinWindowConfiguration {
        switch (transparent, pinToDesktop) {
        case (false, false):
            return SpinWindowConfiguration(
                style: .normal, level: .normal, isTransparent: false, isBorderless: false,
                joinsAllSpaces: false, acceptsMouse: true, hasShadow: true, isMovableByBackground: false)
        case (false, true):
            return SpinWindowConfiguration(
                style: .wallpaper, level: .belowDesktopIcons, isTransparent: false, isBorderless: true,
                joinsAllSpaces: true, acceptsMouse: false, hasShadow: false, isMovableByBackground: false)
        case (true, false):
            return SpinWindowConfiguration(
                style: .floating, level: .normal, isTransparent: true, isBorderless: true,
                joinsAllSpaces: false, acceptsMouse: true, hasShadow: false, isMovableByBackground: true)
        case (true, true):
            return SpinWindowConfiguration(
                style: .floating, level: .aboveDesktopIcons, isTransparent: true, isBorderless: true,
                joinsAllSpaces: true, acceptsMouse: true, hasShadow: false, isMovableByBackground: true)
        }
    }

    /// True when moving from `other` needs a different kind of window object
    /// (as opposed to just resizing the current one).
    func needsNewWindow(comparedTo other: SpinWindowConfiguration?) -> Bool {
        self != other
    }
}

/// Geometry helpers, pure so they can be tested.
enum SpinWindowGeometry {
    static let floatingMargin: CGFloat = 40

    /// First position of the transparent window: bottom right of the visible frame.
    static func defaultFloatingFrame(size: CGSize, visibleFrame: CGRect) -> CGRect {
        CGRect(
            x: visibleFrame.maxX - floatingMargin - size.width,
            y: visibleFrame.minY + floatingMargin,
            width: size.width, height: size.height)
    }

    /// A frame of `size` with the same centre as `frame`.
    static func resized(_ frame: CGRect, to size: CGSize) -> CGRect {
        CGRect(
            x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
            width: size.width, height: size.height)
    }

    /// Frame of `size` around `center`, nudged so it stays inside `bounds` when it fits.
    static func frame(size: CGSize, center: CGPoint, within bounds: CGRect) -> CGRect {
        var frame = CGRect(
            x: center.x - size.width / 2, y: center.y - size.height / 2,
            width: size.width, height: size.height)
        if frame.width <= bounds.width {
            frame.origin.x = min(max(frame.minX, bounds.minX), bounds.maxX - frame.width)
        }
        if frame.height <= bounds.height {
            frame.origin.y = min(max(frame.minY, bounds.minY), bounds.maxY - frame.height)
        }
        return frame
    }

    /// Wallpaper mode: how far the overlay must stay clear of the menu bar and the Dock.
    struct Insets: Equatable {
        var top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat
        static let zero = Insets(top: 0, left: 0, bottom: 0, right: 0)
    }

    static func overlayInsets(screenFrame: CGRect, visibleFrame: CGRect) -> Insets {
        Insets(
            top: max(0, screenFrame.maxY - visibleFrame.maxY),
            left: max(0, visibleFrame.minX - screenFrame.minX),
            bottom: max(0, visibleFrame.minY - screenFrame.minY),
            right: max(0, screenFrame.maxX - visibleFrame.maxX))
    }
}

/// One on-screen window as the window list reports it.
struct SpinCoverWindow: Equatable {
    var bounds: CGRect
    var layer: Int
    var alpha: Double
    var ownerPID: Int32
    /// False for overlay, accessory and background apps (transparent panels, tilers). Their windows may show the wallpaper through.
    var ownerIsRegularApp = true
}

/// Pure coverage rule: is the Spin window hidden by other apps' windows?
enum SpinCoverage {
    static let hiddenFraction = 0.98
    static let minimumAlpha = 0.95
    static let gridColumns = 48
    static let gridRows = 30

    /// Windows that can hide the scene: layer 0, alpha 0.95 or more, not ours, from a regular app.
    /// Limit: the window list has no content opacity, so a transparent terminal (regular app, alpha 1) still counts.
    static func covering(_ windows: [SpinCoverWindow], ownPID: Int32) -> [CGRect] {
        windows
            .filter { $0.layer == 0 && $0.alpha >= minimumAlpha && $0.ownerPID != ownPID && $0.ownerIsRegularApp }
            .map(\.bounds)
    }

    /// Share of `area` under the union of `rects`, sampled on a grid of cell centres.
    static func fraction(of area: CGRect, coveredBy rects: [CGRect]) -> Double {
        guard area.width > 0, area.height > 0, !rects.isEmpty else { return 0 }
        var covered = 0
        for row in 0..<gridRows {
            let y = area.minY + (Double(row) + 0.5) / Double(gridRows) * area.height
            for column in 0..<gridColumns {
                let x = area.minX + (Double(column) + 0.5) / Double(gridColumns) * area.width
                let point = CGPoint(x: x, y: y)
                if rects.contains(where: { $0.contains(point) }) { covered += 1 }
            }
        }
        return Double(covered) / Double(gridColumns * gridRows)
    }

    static func isCovered(area: CGRect, windows: [SpinCoverWindow], ownPID: Int32) -> Bool {
        fraction(of: area, coveredBy: covering(windows, ownPID: ownPID)) >= hiddenFraction
    }

    /// Two covered polls in a row switch to covered; the first uncovered poll switches back.
    static func nextCoveredState(current: Bool, coveredPolls: Int, covered: Bool) -> (state: Bool, coveredPolls: Int) {
        guard covered else { return (false, 0) }
        let polls = coveredPolls + 1
        return (current || polls >= 2, polls)
    }
}

/// Whether anybody can see the scene, apart from window occlusion.
enum SpinPresence: Equatable { case live, covered, away }

/// Decides how the SCNView renders (spec §9.6 step 3).
struct SpinRenderState: Equatable {
    /// True: scene paused, view not playing, no continuous rendering.
    var isPaused: Bool
    var framesPerSecond: Int

    /// - policyPaused: `AppEnvironment.isRenderingPaused`.
    /// - windowVisible: false when the window is hidden, miniaturised or fully occluded.
    /// - transitioning: a scene fade is running and needs frames.
    /// - spinning: the record turns (`SceneInput.isSpinning`).
    /// - animating: an animated change happened within `RenderPolicy.settleTime`.
    /// A settled idle scene (not spinning, nothing animating) is paused.
    static func decide(
        policyPaused: Bool, windowVisible: Bool, transitioning: Bool, lowPower: Bool,
        spinning: Bool = true, animating: Bool = false,
        wallpaper: Bool = false, framing: Framing = .mid
    ) -> SpinRenderState {
        let idle = !(spinning || animating)
        let paused = (policyPaused || !windowVisible || idle) && !transitioning
        return SpinRenderState(
            isPaused: paused,
            framesPerSecond: RenderPolicy.preferredFramesPerSecond(
                lowPower: lowPower, wallpaper: wallpaper, framing: framing, animating: animating))
    }

    /// True when two inputs differ in anything but the progress through the track.
    static func differsBeyondProgress(_ a: SceneInput, _ b: SceneInput) -> Bool {
        var a = a, b = b
        a.progress = 0
        b.progress = 0
        return a != b
    }

    /// Scenes animate their changes only while rendering runs by policy.
    static func shouldAnimateApply(policyPaused: Bool) -> Bool { !policyPaused }

    /// The one-second progress timer only applies while something moves.
    static func shouldTickProgress(isPlaying: Bool, state: SpinRenderState) -> Bool {
        isPlaying && !state.isPaused
    }

    /// After an unanimated apply the still picture needs one redraw.
    static func needsStillRedraw(policyPaused: Bool, state: SpinRenderState) -> Bool {
        state.isPaused || policyPaused
    }
}
