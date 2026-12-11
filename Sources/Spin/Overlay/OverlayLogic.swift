import Foundation

/// Pure rules for the overlay. No SwiftUI, so they are easy to test.
enum OverlayLogic {
    enum Layout: Equatable { case standard, compact }

    static let permissionURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
    static let permissionHint =
        "Allow Spin to control Spotify or Apple Music in System Settings > Privacy & Security > Automation"
    static let lowPowerNote = "Paused for Low Power Mode"
    static let emptyTitle = "Nothing playing"

    enum Note: Equatable {
        case permission, lowPower

        var text: String {
            switch self {
            case .permission: return OverlayLogic.permissionHint
            case .lowPower: return OverlayLogic.lowPowerNote
            }
        }
    }

    static func layout(transparent: Bool) -> Layout { transparent ? .compact : .standard }

    /// m:ss, or h:mm:ss from one hour. Negative and non-finite values show 0:00.
    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    static func title(for track: Track?) -> String {
        guard let t = track?.title.trimmingCharacters(in: .whitespaces), !t.isEmpty else {
            return emptyTitle
        }
        return t
    }

    static func artist(for track: Track?) -> String {
        track?.artist.trimmingCharacters(in: .whitespaces) ?? ""
    }

    static func showsProgress(_ snapshot: PlaybackSnapshot) -> Bool {
        guard let track = snapshot.track else { return false }
        return track.duration > 0
    }

    static func notes(permissionDenied: Bool, renderingPaused: Bool) -> [Note] {
        var result: [Note] = []
        if permissionDenied { result.append(.permission) }
        if renderingPaused { result.append(.lowPower) }
        return result
    }

    static func controlsWanted(isHovering: Bool, acceptsMouse: Bool) -> Bool {
        isHovering && acceptsMouse
    }

    static let fadeInDuration = 0.15
    static let fadeOutDelay = 0.5
    static let fadeOutDuration = 0.25

    static func playPauseSymbol(_ status: PlaybackStatus) -> String {
        status == .playing ? "pause.fill" : "play.fill"
    }

    static func playPauseLabel(_ status: PlaybackStatus) -> String {
        status == .playing ? "Pause" : "Play"
    }
}
