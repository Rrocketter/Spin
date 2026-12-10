// CORE (owned by the architect). Do not edit in a package.
//
// Headless renderer so a scene can be judged without launching the app:
//
//   swift run Spin --snapshot listeningRoom --framing close --out /tmp/room.png
//
// Options (all optional except --snapshot):
//   --snapshot <listeningRoom|afterHours|turntable>
//   --framing <wide|mid|close>     default mid
//   --transparent                  transparent mode (turntable scene)
//   --paused                       record stopped, tonearm at rest
//   --hide-art                     no artwork (plain sleeve and label)
//   --progress <0...1>             default 0.35
//   --recents <0...5>              default 4
//   --size <WxH>                   default 1440x900
//   --out <path>                   default ./snapshots/<scene>-<framing>.png
//
// Motion check (optional):
//   --time <seconds>               start from a "before" state, apply the
//                                  requested state with animated: true, advance
//                                  the scene clock by this long, save that frame
//   --from-paused | --from-playing play state of the "before" state
//   --from-framing <wide|mid|close> framing of the "before" state
//
// Without --time it uses `apply(_:animated: false)`, so a scene must reach its
// final pose without running actions. With --time only SCNAction-driven motion
// advances (verified); implicit SCNTransaction animations do not follow the
// renderer's clock, so scenes must move things with SCNAction.
import AppKit
import Metal
import SceneKit

enum SnapshotTool {
    /// Returns true when a snapshot was requested (the caller then exits).
    static func runIfRequested(_ arguments: [String]) -> Bool {
        guard let flag = arguments.firstIndex(of: "--snapshot") else { return false }
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        guard flag + 1 < arguments.count, let kind = SceneKind(rawValue: arguments[flag + 1]) else {
            fail("--snapshot needs one of: " + SceneKind.allCases.map(\.rawValue).joined(separator: ", "))
        }
        let framing = value("--framing").flatMap(Framing.init(rawValue:)) ?? .mid
        let transparent = arguments.contains("--transparent")
        let paused = arguments.contains("--paused")
        let hideArt = arguments.contains("--hide-art")
        let progress = value("--progress").flatMap(Double.init) ?? 0.35
        let recentCount = min(NowPlayingStore.maxRecents, max(0, value("--recents").flatMap(Int.init) ?? 4))
        var size = CGSize(width: 1440, height: 900)
        if let parts = value("--size")?.lowercased().split(separator: "x"), parts.count == 2,
            let width = Double(parts[0]), let height = Double(parts[1]), width > 0, height > 0
        {
            size = CGSize(width: width, height: height)
        }
        let defaultName = "snapshots/\(kind.rawValue)-\(framing.rawValue)\(transparent ? "-transparent" : "").png"
        let output = URL(fileURLWithPath: value("--out") ?? defaultName)

        let covers = (0..<(recentCount + 1)).map { index in
            Cover(id: "builtin:\(index)", image: BuiltInArtwork.cover(index % BuiltInArtwork.count))
        }
        let input = SceneInput(
            isSpinning: !paused,
            artwork: hideArt ? nil : covers.first,
            recents: Array(covers.dropFirst()),
            framing: kind.supportsFraming ? framing : .mid,
            transparent: transparent,
            progress: progress)

        guard let device = MTLCreateSystemDefaultDevice() else { fail("no Metal device") }
        let started = Date()
        let spinScene = SceneRegistry.make(kind)
        let buildTime = Date().timeIntervalSince(started)
        spinScene.viewportDidChange(aspect: size.width / size.height)

        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = spinScene.scene
        renderer.pointOfView = spinScene.pointOfView
        renderer.autoenablesDefaultLighting = false

        var finalTime: TimeInterval = 0
        if let duration = value("--time").flatMap(Double.init), duration > 0 {
            var before = input
            if arguments.contains("--from-paused") { before.isSpinning = false }
            if arguments.contains("--from-playing") { before.isSpinning = true }
            if kind.supportsFraming, let framing = value("--from-framing").flatMap(Framing.init(rawValue:)) {
                before.framing = framing
            }
            spinScene.apply(before, animated: false)
            let small = CGSize(width: 64, height: 64)
            _ = renderer.snapshot(atTime: 0, with: small, antialiasingMode: .none)
            spinScene.apply(input, animated: true)
            let step = 1.0 / 30.0
            var clock = step
            while clock < duration {
                _ = renderer.snapshot(atTime: clock, with: small, antialiasingMode: .none)
                clock += step
            }
            finalTime = duration
        } else {
            spinScene.apply(input, animated: false)
        }
        let image = renderer.snapshot(atTime: finalTime, with: size, antialiasingMode: .multisampling4X)

        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
        else { fail("could not encode the snapshot") }
        do {
            try FileManager.default.createDirectory(
                at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            try png.write(to: output)
        } catch {
            fail("could not write \(output.path): \(error.localizedDescription)")
        }
        print(String(format: "snapshot %@ (scene built in %.2f s)", output.path, buildTime))
        return true
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("Spin snapshot: \(message)\n".utf8))
        exit(2)
    }
}
