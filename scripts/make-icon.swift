// Draws the Spin app icon with Core Graphics and writes an .iconset folder.
// Usage: swift scripts/make-icon.swift <output.iconset>
// Then:  iconutil -c icns <output.iconset> -o AppIcon.icns
// No asset files are read. Every size is drawn from vectors, not downscaled.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

/// Draws the icon on a 1024 x 1024 canvas (bottom-left origin).
func drawIcon(_ c: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 184, cornerHeight: 184, transform: nil)

    // Tile with a soft drop shadow.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: rgb(0, 0, 0, 0.45))
    c.addPath(tilePath)
    c.setFillColor(rgb(0.8, 0.25, 0.4))
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(tilePath)
    c.clip()
    let sunset = gradient([(0, rgb(0.62, 0.12, 0.42)), (0.55, rgb(0.93, 0.30, 0.36)), (1, rgb(1.0, 0.62, 0.30))])
    c.drawLinearGradient(sunset, start: CGPoint(x: 200, y: 100), end: CGPoint(x: 800, y: 924), options: [])
    // Gentle top-left sheen on the tile.
    let sheen = gradient([(0, rgb(1, 1, 1, 0.28)), (1, rgb(1, 1, 1, 0))])
    c.drawRadialGradient(sheen, startCenter: CGPoint(x: 260, y: 880), startRadius: 0,
                         endCenter: CGPoint(x: 260, y: 880), endRadius: 560, options: [])

    // Record.
    let center = CGPoint(x: 490, y: 490)
    let radius: CGFloat = 335
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -16), blur: 34, color: rgb(0.1, 0, 0.1, 0.55))
    c.setFillColor(rgb(0.07, 0.06, 0.09))
    c.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    c.restoreGState()
    // Grooves.
    c.setLineWidth(2)
    var r: CGFloat = 150
    var toggle = false
    while r < radius - 10 {
        c.setStrokeColor(toggle ? rgb(1, 1, 1, 0.07) : rgb(1, 1, 1, 0.03))
        c.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        r += 9
        toggle.toggle()
    }
    // Two opposite light wedges give the vinyl sheen.
    c.saveGState()
    c.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    c.clip()
    c.setFillColor(rgb(1, 1, 1, 0.10))
    for base in [CGFloat(0.35), CGFloat(0.35) + .pi] {
        c.move(to: center)
        c.addArc(center: center, radius: radius, startAngle: base, endAngle: base + 0.55, clockwise: false)
        c.closePath()
        c.fillPath()
    }
    c.restoreGState()
    // Rim highlight.
    c.setStrokeColor(rgb(1, 1, 1, 0.18))
    c.setLineWidth(3)
    c.strokeEllipse(in: CGRect(x: center.x - radius + 1, y: center.y - radius + 1, width: radius * 2 - 2, height: radius * 2 - 2))

    // Label.
    let labelRadius: CGFloat = 128
    let label = gradient([(0, rgb(1.0, 0.86, 0.35)), (1, rgb(1.0, 0.62, 0.25))])
    c.saveGState()
    c.addEllipse(in: CGRect(x: center.x - labelRadius, y: center.y - labelRadius, width: labelRadius * 2, height: labelRadius * 2))
    c.clip()
    c.drawLinearGradient(label, start: CGPoint(x: center.x - 100, y: center.y + 120),
                         end: CGPoint(x: center.x + 100, y: center.y - 120), options: [])
    c.restoreGState()
    c.setStrokeColor(rgb(0.45, 0.10, 0.25, 0.55))
    c.setLineWidth(6)
    c.strokeEllipse(in: CGRect(x: center.x - 88, y: center.y - 88, width: 176, height: 176))
    c.setFillColor(rgb(0.12, 0.05, 0.12))
    c.fillEllipse(in: CGRect(x: center.x - 20, y: center.y - 20, width: 40, height: 40))

    // Tonearm: pivot at the top right, bent, with a headshell on the record.
    let pivot = CGPoint(x: 800, y: 810)
    let elbow = CGPoint(x: 735, y: 640)
    let head = CGPoint(x: 652, y: 552)
    c.saveGState()
    c.setShadow(offset: CGSize(width: -6, height: -12), blur: 16, color: rgb(0, 0, 0, 0.5))
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.setStrokeColor(rgb(0.93, 0.93, 0.96))
    c.setLineWidth(22)
    c.move(to: pivot)
    c.addLine(to: elbow)
    c.addLine(to: head)
    c.strokePath()
    c.restoreGState()
    c.setStrokeColor(rgb(0.70, 0.71, 0.78))
    c.setLineWidth(6)
    c.setLineCap(.round)
    c.move(to: CGPoint(x: pivot.x - 4, y: pivot.y - 4))
    c.addLine(to: CGPoint(x: elbow.x - 4, y: elbow.y))
    c.strokePath()
    // Headshell.
    c.saveGState()
    c.translateBy(x: head.x, y: head.y)
    c.rotate(by: -0.75)
    let shell = CGPath(roundedRect: CGRect(x: -26, y: -58, width: 52, height: 78), cornerWidth: 12, cornerHeight: 12, transform: nil)
    c.addPath(shell)
    c.setFillColor(rgb(0.16, 0.15, 0.20))
    c.fillPath()
    c.setFillColor(rgb(1.0, 0.70, 0.30))
    c.fill(CGRect(x: -26, y: 8, width: 52, height: 12))
    c.restoreGState()
    // Pivot base.
    let base = gradient([(0, rgb(0.98, 0.98, 1.0)), (1, rgb(0.62, 0.63, 0.72))])
    c.saveGState()
    c.addEllipse(in: CGRect(x: pivot.x - 54, y: pivot.y - 54, width: 108, height: 108))
    c.clip()
    c.drawLinearGradient(base, start: CGPoint(x: pivot.x - 40, y: pivot.y + 50),
                         end: CGPoint(x: pivot.x + 40, y: pivot.y - 50), options: [])
    c.restoreGState()
    c.setFillColor(rgb(0.16, 0.15, 0.20))
    c.fillEllipse(in: CGRect(x: pivot.x - 16, y: pivot.y - 16, width: 32, height: 32))
    c.restoreGState()
}

func render(pixels: Int) -> CGImage {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    let scale = CGFloat(pixels) / 1024
    c.scaleBy(x: scale, y: scale)
    drawIcon(c)
    return c.makeImage()!
}

func write(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "make-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "cannot create \(url.path)"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "make-icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "cannot write \(url.path)"])
    }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift scripts/make-icon.swift <output.iconset>\n".utf8))
    exit(2)
}
let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        try write(render(pixels: base), to: outDir.appendingPathComponent("icon_\(base)x\(base).png"))
        try write(render(pixels: base * 2), to: outDir.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
    }
    print("wrote iconset to \(outDir.path)")
} catch {
    FileHandle.standardError.write(Data("make-icon failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
