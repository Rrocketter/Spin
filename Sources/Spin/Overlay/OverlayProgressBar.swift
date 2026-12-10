import SwiftUI

/// Live progress bar. Reads the snapshot position inside a TimelineView so it
/// moves between 1 s polls. Frozen when not playing.
struct OverlayProgressBar: View {
    let snapshot: PlaybackSnapshot
    var showsTimes = true
    var height: CGFloat = 4
    var fontSize: CGFloat = 11

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            // Use the timeline date only while playing; paused value never changes.
            let date = snapshot.isPlaying ? context.date : snapshot.sampledAt
            let position = snapshot.position(at: date)
            let fraction = snapshot.progress(at: date)
            HStack(spacing: 6) {
                if showsTimes { timeText(OverlayLogic.formatTime(position)) }
                OverlayBarTrack(fraction: fraction, height: height)
                if showsTimes {
                    timeText(OverlayLogic.formatTime(snapshot.track?.duration ?? 0))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback progress")
    }

    private func timeText(_ s: String) -> some View {
        Text(s)
            .font(.system(size: fontSize, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
    }
}

struct OverlayBarTrack: View {
    let fraction: Double
    var height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28))
                Capsule().fill(.white)
                    .frame(width: max(height, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
    }
}
