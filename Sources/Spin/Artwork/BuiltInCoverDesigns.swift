// PACKAGE: bundle-art. Six original, procedural album covers (spec §7.2).
// Everything is drawn with Core Graphics, seeded, and deterministic.
// Coordinates use Core Graphics' bottom-left origin on a 1024 pt canvas.
import AppKit
import CoreGraphics
import CoreText

enum BuiltInCoverDesigns {
    static let size = 1024
    static let side = CGFloat(1024)

    /// Draws the cover for `slot` (0..<6). Pure function of `slot`.
    static func render(slot: Int) -> CGImage {
        TextureKit.draw(width: size, height: size) { context in
            switch slot {
            case 0: orbit(context)
            case 1: weather(context)
            case 2: tidework(context)
            case 3: contour(context)
            case 4: paperMoons(context)
            default: valley(context)
            }
        }
    }

    // MARK: - Helpers

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static func mix(_ a: [CGFloat], _ b: [CGFloat], _ t: CGFloat) -> [CGFloat] {
        (0..<3).map { a[$0] + (b[$0] - a[$0]) * t }
    }

    private static func color(_ c: [CGFloat], _ alpha: CGFloat = 1) -> CGColor { rgb(c[0], c[1], c[2], alpha) }

    private static func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
        CGGradient(
            colorsSpace: TextureKit.sRGB, colors: stops.map { $0.1 } as CFArray,
            locations: stops.map { $0.0 })!
    }

    private static func circle(_ context: CGContext, _ center: CGPoint, _ radius: CGFloat) {
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// Adds seeded per-pixel noise. Call last, as it reads the bitmap directly.
    private static func grain(_ context: CGContext, amount: Float, seed: UInt64) {
        guard let data = context.data else { return }
        let pixels = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
        var random = SeededRandom(seed: seed)
        for index in 0..<(size * size) {
            let delta = (random.unit() - 0.5) * 2 * amount * 255
            for channel in 0..<3 {
                let value = Float(pixels[index * 4 + channel]) + delta
                pixels[index * 4 + channel] = UInt8(max(0, min(255, value)))
            }
        }
    }

    /// Draws one line of text. `anchorX` is the left edge, or the right edge when `alignRight`.
    @discardableResult
    private static func text(
        _ context: CGContext, _ string: String, font name: String, size fontSize: CGFloat,
        color: CGColor, x: CGFloat, y: CGFloat, kern: CGFloat = 0, alignRight: Bool = false,
        stroke: CGFloat = 0
    ) -> CGFloat {
        let font = CTFontCreateWithName(name as CFString, fontSize, nil)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTKernAttributeName: kern,
            kCTForegroundColorFromContextAttributeName: true,
        ]
        let line = CTLineCreateWithAttributedString(
            CFAttributedStringCreate(nil, string as CFString, attributes as CFDictionary))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - kern
        context.saveGState()
        if stroke > 0 {
            context.setStrokeColor(color)
            context.setLineWidth(stroke)
            context.setTextDrawingMode(.stroke)
        } else {
            context.setFillColor(color)
            context.setTextDrawingMode(.fill)
        }
        context.textPosition = CGPoint(x: alignRight ? x - width : x, y: y)
        CTLineDraw(line, context)
        context.restoreGState()
        return width
    }

    /// Font size at which `string` is `width` points wide.
    private static func fittedSize(_ string: String, font name: String, width: CGFloat) -> CGFloat {
        let probe = CTFontCreateWithName(name as CFString, 100, nil)
        let line = CTLineCreateWithAttributedString(
            CFAttributedStringCreate(nil, string as CFString, [kCTFontAttributeName: probe] as CFDictionary))
        return 100 * width / CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    // MARK: - 0. Bold geometry

    private static func orbit(_ c: CGContext) {
        let cream = rgb(0.94, 0.89, 0.78), navy = rgb(0.09, 0.16, 0.30)
        let clay = rgb(0.84, 0.36, 0.22), gold = rgb(0.93, 0.70, 0.22)
        c.setFillColor(cream)
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let center = CGPoint(x: 512, y: 580)
        // Left half navy, right half clay, both clipped to one big disc.
        c.saveGState()
        c.addEllipse(in: CGRect(x: center.x - 350, y: center.y - 350, width: 700, height: 700))
        c.clip()
        c.setFillColor(navy)
        c.fill(CGRect(x: 0, y: 0, width: 512, height: side))
        c.setFillColor(clay)
        c.fill(CGRect(x: 512, y: 0, width: 512, height: side))
        // Concentric rings, colours swapped on each half.
        for (index, radius) in [270, 200, 130].enumerated() {
            let ring = CGFloat(radius)
            let rect = CGRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2)
            c.setLineWidth(index == 1 ? 26 : 14)
            c.saveGState()
            c.clip(to: CGRect(x: 0, y: 0, width: 512, height: side))
            c.setStrokeColor(cream)
            c.strokeEllipse(in: rect)
            c.restoreGState()
            c.saveGState()
            c.clip(to: CGRect(x: 512, y: 0, width: 512, height: side))
            c.setStrokeColor(navy)
            c.strokeEllipse(in: rect)
            c.restoreGState()
        }
        c.restoreGState()
        c.setFillColor(gold)
        circle(c, center, 74)
        c.setFillColor(navy)
        circle(c, center, 18)
        // A small satellite orbiting outside the disc.
        c.setFillColor(gold)
        circle(c, CGPoint(x: 842, y: 880), 44)
        c.setStrokeColor(navy)
        c.setLineWidth(5)
        c.addArc(center: center, radius: 450, startAngle: 0.1, endAngle: 1.45, clockwise: false)
        c.strokePath()
        // Type.
        text(c, "ORBIT LINES", font: "HelveticaNeue-Bold", size: 62, color: navy, x: 80, y: 112, kern: 4)
        text(c, "MARA VENN", font: "HelveticaNeue-Medium", size: 30, color: clay, x: 82, y: 64, kern: 9)
        c.setFillColor(navy)
        c.fill(CGRect(x: 80, y: 168, width: 120, height: 8))
        grain(c, amount: 0.012, seed: 11)
    }

    // MARK: - 1. Gradient field

    private static func weather(_ c: CGContext) {
        let base = gradient([
            (0, rgb(0.05, 0.05, 0.22)), (0.55, rgb(0.26, 0.12, 0.45)), (1, rgb(0.80, 0.38, 0.45)),
        ])
        c.drawLinearGradient(
            base, start: .zero, end: CGPoint(x: 300, y: side),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        func blob(_ center: CGPoint, _ radius: CGFloat, _ col: [CGFloat], _ alpha: CGFloat) {
            let g = gradient([(0, color(col, alpha)), (0.5, color(col, alpha * 0.45)), (1, color(col, 0))])
            c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
        blob(CGPoint(x: 250, y: 780), 620, [1.0, 0.74, 0.50], 0.95)
        blob(CGPoint(x: 800, y: 280), 640, [0.95, 0.25, 0.55], 0.85)
        blob(CGPoint(x: 560, y: 560), 420, [0.30, 0.65, 0.95], 0.50)
        blob(CGPoint(x: 120, y: 120), 460, [0.10, 0.10, 0.45], 0.90)
        // A soft, pale sun with a faint halo.
        let sun = CGPoint(x: 640, y: 640)
        blob(sun, 300, [1.0, 0.92, 0.80], 0.55)
        c.setFillColor(rgb(1.0, 0.95, 0.88, 0.96))
        circle(c, sun, 92)
        // Thin horizontal veils of cloud.
        var random = SeededRandom(seed: 21)
        for _ in 0..<9 {
            let y = CGFloat(random.unit()) * 520 + 120
            let x = CGFloat(random.unit()) * 700 - 100
            let w = CGFloat(random.unit()) * 400 + 220
            let g = gradient([(0, rgb(1, 1, 1, 0)), (0.5, rgb(1, 0.9, 0.9, 0.22)), (1, rgb(1, 1, 1, 0))])
            c.saveGState()
            c.clip(to: CGRect(x: x, y: y, width: w, height: 5 + CGFloat(random.unit()) * 8))
            c.drawLinearGradient(g, start: CGPoint(x: x, y: y), end: CGPoint(x: x + w, y: y), options: [])
            c.restoreGState()
        }
        text(c, "Slow Weather", font: "HelveticaNeue-UltraLight", size: 92, color: rgb(1, 0.96, 0.92), x: 74, y: 118, kern: 1)
        text(c, "PALE HARBOR", font: "HelveticaNeue-Light", size: 28, color: rgb(1, 0.92, 0.88, 0.9), x: 80, y: 68, kern: 12)
        grain(c, amount: 0.035, seed: 22)
    }

    // MARK: - 2. Typographic

    private static func tidework(_ c: CGContext) {
        let red = rgb(0.88, 0.20, 0.13), cream = rgb(0.98, 0.93, 0.82), ink = rgb(0.08, 0.07, 0.07)
        c.setFillColor(red)
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let face = "HelveticaNeue-CondensedBlack"
        let fontSize = min(fittedSize("TIDE", font: face, width: 880), fittedSize("WORK", font: face, width: 880))
        let cap = CTFontGetCapHeight(CTFontCreateWithName(face as CFString, fontSize, nil))
        let top = side - 70
        let baseline1 = top - cap
        let baseline2 = baseline1 - cap - 34
        text(c, "TIDE", font: face, size: fontSize, color: cream, x: 72, y: baseline1)
        text(c, "WORK", font: face, size: fontSize, color: cream, x: 72, y: baseline2, stroke: 7)
        // Wave rule between the lines.
        c.setStrokeColor(ink)
        c.setLineWidth(5)
        c.beginPath()
        let waveY = baseline1 - 17
        c.move(to: CGPoint(x: 72, y: waveY))
        var x: CGFloat = 72
        while x <= 952 {
            c.addLine(to: CGPoint(x: x, y: waveY + 7 * sin((x - 72) / 880 * 2 * .pi * 11)))
            x += 4
        }
        c.strokePath()
        // Footer.
        let footer = baseline2 - 70
        c.setFillColor(ink)
        c.fill(CGRect(x: 72, y: footer + 38, width: 880, height: 4))
        text(c, "OSKAR LIND", font: "HelveticaNeue-Bold", size: 32, color: ink, x: 72, y: footer - 8, kern: 6)
        text(c, "SLACK WATER", font: "HelveticaNeue-Medium", size: 32, color: ink, x: 952, y: footer - 8, kern: 6, alignRight: true)
        grain(c, amount: 0.02, seed: 33)
    }

    // MARK: - 3. Line pattern (moire)

    private static func contour(_ c: CGContext) {
        c.setFillColor(rgb(0.04, 0.04, 0.09))
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.setBlendMode(.plusLighter)
        c.setLineWidth(2.6)
        let sets: [(CGPoint, CGColor)] = [
            (CGPoint(x: 400, y: 600), rgb(1.0, 0.45, 0.20)),
            (CGPoint(x: 640, y: 450), rgb(0.15, 0.80, 0.95)),
        ]
        for (center, col) in sets {
            c.setStrokeColor(col)
            var radius: CGFloat = 10
            let rings = CGMutablePath()
            while radius < 880 {
                rings.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                radius += 14
            }
            c.addPath(rings)
            c.strokePath()
        }
        c.setBlendMode(.normal)
        // Vignette so the corners fall away.
        let vignette = gradient([(0, rgb(0, 0, 0.02, 0)), (0.62, rgb(0, 0, 0.02, 0)), (1, rgb(0, 0, 0.02, 0.88))])
        c.drawRadialGradient(
            vignette, startCenter: CGPoint(x: 512, y: 512), startRadius: 0,
            endCenter: CGPoint(x: 512, y: 512), endRadius: 760, options: [])
        c.setFillColor(rgb(0.04, 0.04, 0.09, 0.82))
        c.fill(CGRect(x: 380, y: 40, width: 600, height: 120))
        text(c, "CONTOUR", font: "Futura-Medium", size: 64, color: rgb(0.96, 0.95, 0.92), x: 952, y: 104, kern: 22, alignRight: true)
        text(c, "IVY KESTREL", font: "Futura-Medium", size: 26, color: rgb(1.0, 0.55, 0.30), x: 950, y: 60, kern: 10, alignRight: true)
        grain(c, amount: 0.02, seed: 44)
    }

    // MARK: - 4. Risograph

    private static func paperMoons(_ c: CGContext) {
        c.setFillColor(rgb(0.95, 0.92, 0.84))
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.setBlendMode(.multiply)
        // Ink 1: fluorescent pink, solid disc, slightly off register.
        c.setFillColor(rgb(1.0, 0.42, 0.55))
        circle(c, CGPoint(x: 400, y: 590), 300)
        // Ink 2: teal halftone disc, dot size grows towards the bottom.
        let tealCenter = CGPoint(x: 628, y: 480)
        c.saveGState()
        c.addEllipse(in: CGRect(x: tealCenter.x - 300, y: tealCenter.y - 300, width: 600, height: 600))
        c.clip()
        c.setFillColor(rgb(0.0, 0.58, 0.64))
        let pitch: CGFloat = 17
        var row = 0
        var y = tealCenter.y - 310
        while y < tealCenter.y + 310 {
            var x = tealCenter.x - 310 + (row % 2 == 0 ? 0 : pitch / 2)
            let t = (y - (tealCenter.y - 300)) / 600  // 0 at the bottom
            let radius = pitch * (0.18 + 0.42 * (1 - t))
            while x < tealCenter.x + 310 {
                circle(c, CGPoint(x: x, y: y), radius)
                x += pitch
            }
            y += pitch * 0.87
            row += 1
        }
        c.restoreGState()
        // Ink 3: yellow crescent moon lines.
        c.setFillColor(rgb(1.0, 0.86, 0.15))
        let moon = CGPoint(x: 780, y: 800)
        c.saveGState()
        c.addEllipse(in: CGRect(x: moon.x - 120, y: moon.y - 120, width: 240, height: 240))
        c.addEllipse(in: CGRect(x: moon.x - 60, y: moon.y - 90, width: 220, height: 220))
        c.clip(using: .evenOdd)
        circle(c, moon, 130)
        c.restoreGState()
        c.setBlendMode(.normal)
        // Speckle and paper grain, riso style: random paper-coloured pinholes.
        var random = SeededRandom(seed: 55)
        c.setFillColor(rgb(0.95, 0.92, 0.84, 0.85))
        for _ in 0..<3200 {
            let p = CGPoint(x: CGFloat(random.unit()) * side, y: CGFloat(random.unit()) * side)
            circle(c, p, 0.8 + CGFloat(random.unit()) * 2.4)
        }
        let ink = rgb(0.10, 0.12, 0.32)
        text(c, "Paper Moons", font: "Futura-Bold", size: 72, color: ink, x: 72, y: 100, kern: 2)
        text(c, "JUNIPER & THE LAMPS", font: "Futura-Medium", size: 26, color: ink, x: 76, y: 56, kern: 7)
        grain(c, amount: 0.05, seed: 56)
    }

    // MARK: - 5. Duotone landscape

    private static func valley(_ c: CGContext) {
        let skyTop = gradient([(0, rgb(0.98, 0.78, 0.55)), (1, rgb(0.92, 0.42, 0.28))])
        c.drawLinearGradient(skyTop, start: CGPoint(x: 0, y: 330), end: CGPoint(x: 0, y: side), options: [])
        let sun = CGPoint(x: 600, y: 640)
        let glow = gradient([(0, rgb(1, 0.92, 0.75, 0.9)), (1, rgb(1, 0.8, 0.6, 0))])
        c.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 420, options: [])
        c.setFillColor(rgb(1.0, 0.94, 0.80))
        circle(c, sun, 110)
        let far: [CGFloat] = [0.96, 0.60, 0.42], near: [CGFloat] = [0.06, 0.09, 0.24]
        let haze: [CGFloat] = [1.0, 0.82, 0.66]
        var random = SeededRandom(seed: 66)
        let layers = 7
        for layer in 0..<layers {
            let t = CGFloat(layer) / CGFloat(layers - 1)
            let tone = mix(far, near, pow(t, 0.8))
            let baseline = 560 - t * 440
            let amplitude = 70 + t * 70
            let phases = (0..<3).map { _ in CGFloat(random.unit()) * 6.28 }
            let freq = 1 + t * 0.6
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -10, y: 0))
            var x: CGFloat = -10
            while x <= 1034 {
                let u = x / side * 2 * .pi
                let h = 0.5 * sin(u * freq + phases[0]) + 0.3 * sin(u * 2.3 * freq + phases[1])
                    + 0.2 * abs(sin(u * 5.1 + phases[2]))
                path.addLine(to: CGPoint(x: x, y: baseline + amplitude * h))
                x += 6
            }
            path.addLine(to: CGPoint(x: 1034, y: 0))
            path.closeSubpath()
            c.saveGState()
            c.addPath(path)
            c.clip()
            let fill = gradient([(0, color(mix(tone, haze, 0.45))), (1, color(tone))])
            c.drawLinearGradient(
                fill, start: CGPoint(x: 0, y: baseline - amplitude), end: CGPoint(x: 0, y: baseline + amplitude),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        // A few birds against the sun.
        c.setStrokeColor(rgb(0.30, 0.12, 0.18))
        c.setLineWidth(4)
        c.setLineCap(.round)
        for (dx, dy, s) in [(-60, 90, 1.0), (10, 130, 0.8), (-120, 150, 0.6)] as [(CGFloat, CGFloat, CGFloat)] {
            let p = CGPoint(x: sun.x + dx, y: sun.y + dy)
            c.move(to: CGPoint(x: p.x - 18 * s, y: p.y + 6 * s))
            c.addQuadCurve(to: p, control: CGPoint(x: p.x - 8 * s, y: p.y + 14 * s))
            c.addQuadCurve(to: CGPoint(x: p.x + 18 * s, y: p.y + 6 * s), control: CGPoint(x: p.x + 8 * s, y: p.y + 14 * s))
            c.strokePath()
        }
        let cream = rgb(1.0, 0.93, 0.80)
        text(c, "THE LONG VALLEY", font: "Futura-Medium", size: 50, color: cream, x: 72, y: 100, kern: 10)
        text(c, "DUNE ATLAS", font: "Futura-Medium", size: 24, color: rgb(0.96, 0.60, 0.42), x: 76, y: 56, kern: 10)
        grain(c, amount: 0.03, seed: 67)
    }
}
