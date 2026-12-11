// PACKAGE: app-shell. The still that sits behind the overlay's holes (spec §9.7). macOS
// draws the lock screen from the desktop picture, so a still of the same scene, camera
// and aspect makes the holes blend with the live overlay. Rendering runs off the main
// thread. The key and the scene builder are pure, so tests reach them.
import AppKit
import ImageIO
import Metal
import SceneKit
import UniformTypeIdentifiers

/// What makes one still differ from the next: scene, framing, size, and the covers shown
/// (sleeve and label, and the side stack). A new cover renders a new still, so the hole
/// interior matches the live scene. The 20 s debounce merges bursts; sleep and screen saver signals flush it early.
struct LockScreenStillKey: Equatable {
    var scene: SceneKind
    var framing: Framing
    var pixelWidth: Int
    var pixelHeight: Int
    /// Id of the cover on the sleeve and label; nil when no art is shown.
    var artworkID: String?
    var recentIDs: [String]

    init(scene: SceneKind, framing: Framing, pixelSize: CGSize, artworkID: String? = nil, recentIDs: [String] = []) {
        self.scene = scene
        self.artworkID = artworkID
        self.recentIDs = recentIDs
        self.framing = scene.supportsFraming ? framing : .mid
        pixelWidth = Int(pixelSize.width.rounded())
        pixelHeight = Int(pixelSize.height.rounded())
    }
}

enum LockScreenStillPlan {
    /// Wait this long after a change, so a burst of changes renders once.
    static let debounce: TimeInterval = 20
    static let maxRetries = 3

    static func retryDelay(afterFailures failures: Int) -> TimeInterval { Double(failures) * 5 }
}

/// The one place where the live overlay and the still get their scene and input, so
/// camera, field of view and lighting cannot drift apart.
enum LockScreenSceneBuilder {
    /// The still key for `input` (the live input) on a screen of `pixelSize`.
    static func stillKey(settings: AppSettings, input: SceneInput, pixelSize: CGSize) -> LockScreenStillKey {
        LockScreenStillKey(
            scene: settings.scene, framing: settings.framing, pixelSize: pixelSize,
            artworkID: input.artwork?.id, recentIDs: input.recents.map(\.id))
    }

    /// The overlay's input from settings and playback.
    static func input(settings: AppSettings, store: NowPlayingStore, now: Date = Date()) -> SceneInput {
        SceneInput.make(
            snapshot: store.snapshot, artwork: store.artwork, recents: store.recents,
            framing: settings.scene.supportsFraming ? settings.framing : .mid,
            transparent: false, hideArtWhenPaused: settings.hideArtWhenPaused, now: now)
    }

    /// The same input with the record at rest. Spin and time are the only differences.
    static func stillInput(from live: SceneInput) -> SceneInput {
        var input = live
        input.isSpinning = false
        input.progress = 0
        return input
    }

    /// A scene in its final pose for `aspect` (width / height). `aspect` is nil while the view has no size yet.
    static func make(kind: SceneKind, aspect: CGFloat?, input: SceneInput) -> SpinScene {
        let scene = SceneRegistry.make(kind)
        if let aspect, aspect > 0 { scene.viewportDidChange(aspect: aspect) }
        scene.apply(input, animated: false)
        return scene
    }
}

enum LockScreenStillRenderer {
    private static let queue = DispatchQueue(label: "spin.lockscreen", qos: .utility)

    /// Renders on a background queue and calls `completion` on the main queue with the new
    /// file, or nil on failure. The scene is built fresh and thrown away, so the live scene
    /// is never touched from a second thread.
    static func render(
        kind: SceneKind, input: SceneInput, pixelSize: CGSize, directory: URL,
        completion: @escaping (URL?) -> Void
    ) {
        queue.async {
            let url = autoreleasepool { () -> URL? in
                guard let image = renderScene(kind: kind, input: input, pixelSize: pixelSize) else { return nil }
                return write(image, to: directory)
            }
            DispatchQueue.main.async { completion(url) }
        }
    }

    static func renderScene(kind: SceneKind, input: SceneInput, pixelSize: CGSize) -> CGImage? {
        guard pixelSize.width > 0, pixelSize.height > 0, let device = MTLCreateSystemDefaultDevice() else { return nil }
        let spinScene = LockScreenSceneBuilder.make(kind: kind, aspect: pixelSize.width / pixelSize.height, input: input)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = spinScene.scene
        renderer.pointOfView = spinScene.pointOfView
        renderer.autoenablesDefaultLighting = false
        let image = renderer.snapshot(atTime: 0, with: pixelSize, antialiasingMode: .multisampling4X)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Writes a PNG with a new unique name, then trims the folder to the newest files.
    static func write(_ image: CGImage, to directory: URL) -> URL? {
        let file = LockScreenFiles.newFileURL(in: directory)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
        } catch {
            return nil
        }
        LockScreenFiles.rotate(in: directory)
        return file
    }
}
