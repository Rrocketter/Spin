// CORE (owned by the architect). Do not edit in a package.
import CoreGraphics
import Foundation
import SceneKit

/// Everything a scene needs to draw one state. Derived in exactly one place
/// (`SceneInput.make`), so the three scenes never re-implement app rules.
struct SceneInput: Equatable {
    /// Platter turns and the tonearm sits on the record.
    var isSpinning: Bool
    /// Cover for the sleeve and the record label. `nil` means "show no art":
    /// a plain sleeve and a plain label (hide-art-when-paused, or nothing loaded yet).
    var artwork: Cover?
    /// Covers for the stack beside the turntable, newest first, at most
    /// `NowPlayingStore.maxRecents`. Not affected by hide-art-when-paused.
    var recents: [Cover]
    /// Camera framing. Always `.mid` for scenes without framings.
    var framing: Framing
    /// Transparent mode: no backdrop, clear background, alpha must survive.
    var transparent: Bool
    /// 0...1 through the track. Drives the tonearm's sweep across the grooves.
    var progress: Double

    static let placeholder = SceneInput(
        isSpinning: false, artwork: nil, recents: [], framing: .mid, transparent: false, progress: 0)

    /// The one place where playback state and settings become scene state.
    static func make(
        snapshot: PlaybackSnapshot,
        artwork: Cover?,
        recents: [Cover],
        framing: Framing,
        transparent: Bool,
        hideArtWhenPaused: Bool,
        now: Date = Date()
    ) -> SceneInput {
        let hideArt = hideArtWhenPaused && snapshot.status != .playing
        return SceneInput(
            isSpinning: snapshot.status == .playing,
            artwork: hideArt ? nil : artwork,
            recents: Array(recents.prefix(NowPlayingStore.maxRecents)),
            framing: framing,
            transparent: transparent,
            progress: snapshot.progress(at: now))
    }
}

/// A fully built, live scene. One class per `SceneKind`, each in its own package.
///
/// Contract (spec §8.1):
/// - `init()` builds all geometry, materials, lights and the camera in code.
///   It must not touch the network or disk and should finish in under ~0.7 s.
/// - `apply` is called on the main thread whenever the input changes, and about
///   once per second while playing (for `progress`). It must be cheap and
///   idempotent: diff against the last input, swap textures only when
///   `artwork?.id` or the recents ids change.
/// - `animated == false` means "jump to the final pose now" (used by the
///   snapshot tool and while rendering is paused). No SCNAction/SCNTransaction
///   may be needed to reach the correct picture.
protocol SpinScene: AnyObject {
    init()
    var kind: SceneKind { get }
    var scene: SCNScene { get }
    /// The camera node the view renders from. The scene moves it between framings.
    var pointOfView: SCNNode { get }
    func apply(_ input: SceneInput, animated: Bool)
    /// Viewport aspect (width / height) changed. Optional: adjust field of view.
    func viewportDidChange(aspect: CGFloat)
}

extension SpinScene {
    func viewportDidChange(aspect: CGFloat) {}
}

/// Builds the scene class for a kind. The class names are fixed.
enum SceneRegistry {
    static func make(_ kind: SceneKind) -> SpinScene {
        switch kind {
        case .listeningRoom: return ListeningRoomScene()
        case .afterHours: return AfterHoursScene()
        case .turntable: return TurntableScene()
        }
    }
}

/// Fixed geometry contract of `TurntableRig` (spec §8.2). Metres, real-world
/// scale. Rig space: origin on the supporting surface under the centre of the
/// plinth, +X right, +Y up, +Z toward the viewer (the front of the turntable).
/// The rig carries no lights and no camera.
enum RigMetrics {
    // Turntable body.
    static let plinthWidth: CGFloat = 0.45      // X
    static let plinthDepth: CGFloat = 0.36      // Z
    static let plinthTopY: CGFloat = 0.062      // feet 0.012 + plinth 0.050
    static let recordRadius: CGFloat = 0.1508   // 12-inch LP
    static let labelRadius: CGFloat = 0.050
    /// Centre of the record's top face. The platter spins about +Y through here.
    static let recordCenter = SCNVector3(-0.055, 0.086, 0.0)
    /// Tonearm pivot (top of the pivot post).
    static let tonearmPivot = SCNVector3(0.165, 0.115, -0.105)

    // Now-playing sleeve: stands on a small easel left of the turntable.
    // It must stay inside X -0.70 ... -0.25.
    static let sleeveSide: CGFloat = 0.315
    static let sleeveCenter = SCNVector3(-0.470, 0.170, -0.050)

    // Recently played stack: right of the turntable, base on the surface.
    // It must stay inside X +0.25 ... +0.70.
    static let stackCenter = SCNVector3(0.470, 0.0, 0.0)

    // Whole rig bounding box, centred on the origin in X and Z.
    static let footprintWidth: CGFloat = 1.40   // X: -0.70 ... +0.70
    static let footprintDepth: CGFloat = 0.46   // Z: -0.23 ... +0.23
    static let footprintHeight: CGFloat = 0.42  // Y: 0 ... 0.42
    /// Smallest table top a room must provide under the rig.
    static let minimumSurface = CGSize(width: 1.46, height: 0.50)

    /// 33 1/3 rpm in radians per second (about 3.4907).
    static let platterRadiansPerSecond: Double = (100.0 / 3.0) / 60.0 * 2.0 * Double.pi
}
