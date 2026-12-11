import AppKit
import SwiftUI

/// Root SwiftUI overlay laid over the SCNView. It fills the window; the app
/// shell supplies `store`, `settings`, `power` and `interaction` as environment
/// objects. Only the transport buttons and the permission hint take the mouse.
struct NowPlayingOverlay: View {
    @EnvironmentObject private var store: NowPlayingStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var power: PowerMonitor
    @EnvironmentObject private var interaction: InteractionState

    @State private var controlsShown = false
    @State private var hideTask: Task<Void, Never>?

    init() {}

    private var wanted: Bool {
        OverlayLogic.controlsWanted(isHovering: interaction.isHovering, acceptsMouse: interaction.acceptsMouse)
    }

    private var notes: [OverlayLogic.Note] {
        OverlayLogic.notes(
            permissionDenied: store.permissionDenied,
            renderingPaused: RenderPolicy.isPaused(
                scene: settings.effectiveScene, lowPower: power.isLowPower))
    }

    var body: some View {
        Group {
            switch OverlayLogic.layout(transparent: settings.transparent) {
            case .standard: standard
            case .compact: compact
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear { controlsShown = wanted }
        .onChange(of: wanted) { _, now in updateControls(now) }
        .onDisappear { hideTask?.cancel() }
    }

    private func updateControls(_ want: Bool) {
        hideTask?.cancel()
        if want {
            withAnimation(.easeOut(duration: OverlayLogic.fadeInDuration)) { controlsShown = true }
        } else {
            hideTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(OverlayLogic.fadeOutDelay * 1e9))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: OverlayLogic.fadeOutDuration)) { controlsShown = false }
            }
        }
    }

    // MARK: Standard

    private var standard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if interaction.acceptsMouse { controls(diameter: 34, icon: 14) }
            VStack(alignment: .leading, spacing: 3) {
                Text(OverlayLogic.title(for: store.snapshot.track))
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(1).truncationMode(.tail)
                if !OverlayLogic.artist(for: store.snapshot.track).isEmpty {
                    Text(OverlayLogic.artist(for: store.snapshot.track))
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            .allowsHitTesting(false)
            if OverlayLogic.showsProgress(store.snapshot) {
                OverlayProgressBar(snapshot: store.snapshot)
                    .frame(width: 260)
                    .allowsHitTesting(false)
            }
            notesView(fontSize: 11)
        }
        .foregroundStyle(.white)
        .frame(width: 260, alignment: .leading)
        .padding(18)
        .background(alignment: .leading) { backing(corner: 18) }
        .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 1)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    // MARK: Compact

    private var compact: some View {
        VStack(spacing: 6) {
            if interaction.acceptsMouse { controls(diameter: 32, icon: 12) }
            VStack(spacing: 4) {
                compactLine
                .font(.system(size: 11))
                .lineLimit(1).truncationMode(.tail)
                .allowsHitTesting(false)
                if OverlayLogic.showsProgress(store.snapshot) {
                    OverlayProgressBar(snapshot: store.snapshot, showsTimes: false, height: 2)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
            .frame(maxWidth: 300)
            .background(.ultraThinMaterial, in: Capsule())
            .background(Capsule().fill(.black.opacity(0.35)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            notesView(fontSize: 10)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.4), radius: 4, x: 0, y: 1)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var compactLine: Text {
        let artist = OverlayLogic.artist(for: store.snapshot.track)
        let title = Text(OverlayLogic.title(for: store.snapshot.track)).fontWeight(.semibold)
        guard !artist.isEmpty else { return title }
        return title + Text("  \u{2013}  " + artist).foregroundColor(.white.opacity(0.8))
    }

    // MARK: Pieces

    @ViewBuilder
    private func backing(corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.black.opacity(0.28)))
            .allowsHitTesting(false)
    }

    private func controls(diameter: CGFloat, icon: CGFloat) -> some View {
        OverlayHoverControls(status: store.snapshot.status, diameter: diameter, iconSize: icon) {
            store.perform($0)
        }
        .opacity(controlsShown ? 1 : 0)
        .allowsHitTesting(controlsShown && wanted)
        .accessibilityHidden(!controlsShown)
    }

    @ViewBuilder
    private func notesView(fontSize: CGFloat) -> some View {
        ForEach(notes, id: \.self) { note in
            switch note {
            case .permission:
                Button {
                    NSWorkspace.shared.open(OverlayLogic.permissionURL)
                } label: {
                    Text(note.text).underline()
                        .font(.system(size: fontSize))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens System Settings")
            case .lowPower:
                Text(note.text)
                    .font(.system(size: fontSize))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .allowsHitTesting(false)
            }
        }
    }
}
