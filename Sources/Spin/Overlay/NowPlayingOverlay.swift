// PACKAGE: overlay. STUB: keep the type name and `init()`, replace the body.
// TODO(overlay): track title, artist, live progress bar, hover controls (spec §12).
import SwiftUI

/// Root SwiftUI overlay laid over the SCNView. It fills the window; the app
/// shell supplies `store`, `settings`, `power` and `interaction` as environment
/// objects and applies safe-area padding around it.
struct NowPlayingOverlay: View {
    @EnvironmentObject private var store: NowPlayingStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var power: PowerMonitor
    @EnvironmentObject private var interaction: InteractionState

    init() {}

    var body: some View {
        VStack(alignment: .leading) {
            Spacer()
            Text(store.snapshot.track?.title ?? "Nothing playing").font(.headline)
            Text(store.snapshot.track?.artist ?? "").font(.subheadline)
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}
