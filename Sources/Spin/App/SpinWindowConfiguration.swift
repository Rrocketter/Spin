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

/// Decides how the SCNView renders (spec §9.6 step 3).
struct SpinRenderState: Equatable {
    /// True: scene paused, view not playing, no continuous rendering.
    var isPaused: Bool
    var framesPerSecond: Int

    /// - policyPaused: `AppEnvironment.isRenderingPaused`.
    /// - windowVisible: false when the window is hidden, miniaturised or fully occluded.
    /// - transitioning: a scene fade is running and needs frames.
    static func decide(policyPaused: Bool, windowVisible: Bool, transitioning: Bool, lowPower: Bool) -> SpinRenderState {
        let paused = (policyPaused || !windowVisible) && !transitioning
        return SpinRenderState(isPaused: paused, framesPerSecond: RenderPolicy.preferredFramesPerSecond(lowPower: lowPower))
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
