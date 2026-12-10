import SwiftUI

/// Previous, play/pause, next. Only these buttons take mouse events.
struct OverlayHoverControls: View {
    let status: PlaybackStatus
    var diameter: CGFloat = 34
    var iconSize: CGFloat = 14
    let perform: (PlaybackCommand) -> Void

    var body: some View {
        HStack(spacing: 8) {
            button("backward.fill", "Previous track", .previous)
            button(OverlayLogic.playPauseSymbol(status), OverlayLogic.playPauseLabel(status), .playPause)
            button("forward.fill", "Next track", .next)
        }
    }

    private func button(_ symbol: String, _ label: String, _ command: PlaybackCommand) -> some View {
        Button { perform(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background(.ultraThinMaterial, in: Circle())
                .background(Circle().fill(.black.opacity(0.25)))
                .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}
