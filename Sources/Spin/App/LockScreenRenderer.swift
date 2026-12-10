// PACKAGE: app-shell. Renders the lock screen still off the main thread (spec §9.7).
import AppKit
import ImageIO
import Metal
import SceneKit
import UniformTypeIdentifiers

enum LockScreenRenderer {
    /// What the now-playing card shows. The track position is left out on
    /// purpose: a still would show a stale bar while the music goes on.
    struct Card: Equatable {
        var title: String
        var artist: String

        init(track: Track?) {
            title = OverlayLogic.title(for: track)
            artist = OverlayLogic.artist(for: track)
        }
    }

    private static let queue = DispatchQueue(label: "spin.lockscreen", qos: .utility)

    /// Renders on a background queue and calls `completion` on the main queue
    /// with the new file, or nil on failure. The scene is built fresh and thrown
    /// away, so the live scene is never touched from a second thread and no
    /// scene memory stays allocated between stills.
    static func renderStill(
        kind: SceneKind, input: SceneInput, card: Card, pixelSize: CGSize, scale: CGFloat,
        directory: URL, completion: @escaping (URL?) -> Void
    ) {
        queue.async {
            let url = autoreleasepool { () -> URL? in
                guard let scene = renderScene(kind: kind, input: input, pixelSize: pixelSize),
                    let composed = compose(scene, card: card, scale: scale)
                else { return nil }
                return write(composed, to: directory)
            }
            DispatchQueue.main.async { completion(url) }
        }
    }

    // MARK: Steps (internal for tests)

    static func renderScene(kind: SceneKind, input: SceneInput, pixelSize: CGSize) -> CGImage? {
        guard pixelSize.width > 0, pixelSize.height > 0, let device = MTLCreateSystemDefaultDevice() else { return nil }
        let spinScene = SceneRegistry.make(kind)
        spinScene.viewportDidChange(aspect: pixelSize.width / pixelSize.height)
        spinScene.apply(input, animated: false)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = spinScene.scene
        renderer.pointOfView = spinScene.pointOfView
        renderer.autoenablesDefaultLighting = false
        let image = renderer.snapshot(atTime: 0, with: pixelSize, antialiasingMode: .multisampling4X)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Draws the card bottom left, in the style of the overlay (spec §12.3, standard layout).
    static func compose(_ base: CGImage, card: Card, scale: CGFloat) -> CGImage? {
        let width = base.width, height = base.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))

        let margin = 24 * scale, pad = 18 * scale
        let textWidth = min(260 * scale, CGFloat(width) - 2 * (margin + pad))
        guard textWidth > 0 else { return context.makeImage() }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 6 * scale
        shadow.shadowOffset = NSSize(width: 0, height: -1 * scale)
        func attributes(size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) -> [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: size * scale, weight: weight),
             .foregroundColor: NSColor.white.withAlphaComponent(alpha),
             .paragraphStyle: paragraph, .shadow: shadow]
        }
        let title = NSAttributedString(string: card.title, attributes: attributes(size: 20, weight: .semibold, alpha: 1))
        let artist = NSAttributedString(string: card.artist, attributes: attributes(size: 14, weight: .regular, alpha: 0.85))
        let titleHeight = ceil(title.size().height)
        let artistHeight = card.artist.isEmpty ? 0 : ceil(artist.size().height)
        let gap = card.artist.isEmpty ? 0 : 3 * scale
        let box = CGRect(
            x: margin, y: margin, width: textWidth + 2 * pad,
            height: titleHeight + gap + artistHeight + 2 * pad)

        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.current = previous }
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: box, xRadius: 18 * scale, yRadius: 18 * scale).fill()
        let x = box.minX + pad
        let artistY = box.minY + pad
        if artistHeight > 0 {
            artist.draw(in: CGRect(x: x, y: artistY, width: textWidth, height: artistHeight))
        }
        title.draw(in: CGRect(x: x, y: artistY + artistHeight + gap, width: textWidth, height: titleHeight))
        return context.makeImage()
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
