// PACKAGE: listening-room. Every texture of the room is generated here (no files).
import AppKit
import SceneKit

/// Generated maps, shared. Materials are cheap to make per node (tiling differs per surface).
final class ListeningRoomMaterials {
    struct Maps {
        let albedo: CGImage
        let roughness: CGImage
        let normal: CGImage
    }

    /// One set per process: scene builds share the images (spec §8.1).
    static let shared = ListeningRoomMaterials()

    let plaster: Maps
    let teak: Maps
    let oak: Maps
    let weave: Maps
    let fabric: Maps
    let leaf: Maps
    let glaze: Maps
    let sky: CGImage
    let spines: CGImage
    let prints: [CGImage]

    private init() {
        plaster = ListeningRoomMaterials.makePlaster()
        teak = ListeningRoomMaterials.makeWood(
            seed: 11, bands: 6,
            stops: [
                (0, NSColor(srgbRed: 0.22, green: 0.12, blue: 0.07, alpha: 1)),
                (0.45, NSColor(srgbRed: 0.42, green: 0.25, blue: 0.14, alpha: 1)),
                (1, NSColor(srgbRed: 0.56, green: 0.37, blue: 0.22, alpha: 1)),
            ])
        oak = ListeningRoomMaterials.makeFloor()
        weave = ListeningRoomMaterials.makeWeave()
        fabric = ListeningRoomMaterials.makeFabric()
        leaf = ListeningRoomMaterials.makeLeaf()
        glaze = ListeningRoomMaterials.makeGlaze()
        sky = ListeningRoomMaterials.makeSky()
        spines = ListeningRoomMaterials.makeSpines()
        prints = ListeningRoomMaterials.makePrints()
    }

    // MARK: Material factories

    func material(_ name: String, _ maps: Maps, tiling: (u: Float, v: Float) = (1, 1), normal: CGFloat = 1
    ) -> SCNMaterial {
        PBR.material(
            name, albedo: maps.albedo, roughness: maps.roughness, normal: maps.normal, normalIntensity: normal,
            tiling: tiling)
    }

    func paint(_ name: String, color: NSColor, roughness: CGFloat = 0.5) -> SCNMaterial {
        PBR.material(name, albedo: color, roughness: roughness, normal: plaster.normal, normalIntensity: 0.25,
            tiling: (3, 3))
    }

    func brass(_ name: String = "lr.brass") -> SCNMaterial {
        PBR.material(
            name, albedo: NSColor(srgbRed: 0.86, green: 0.66, blue: 0.36, alpha: 1), roughness: 0.32, metalness: 1.0)
    }

    // MARK: Generators

    private static func makePlaster() -> Maps {
        let large = Field.noise(size: 512, cellsX: 3, cellsY: 3, octaves: 5, seed: 101)
        let fine = Field.noise(size: 512, cellsX: 48, cellsY: 48, octaves: 2, seed: 103)
        let mix = large.combined(with: fine) { 0.7 * $0 + 0.3 * $1 }
        let albedo = TextureKit.colorRamp(
            mix.map { min(1, max(0, 0.25 + ($0 - 0.3) * 1.1)) },
            stops: [
                (0, NSColor(srgbRed: 0.78, green: 0.71, blue: 0.60, alpha: 1)),
                (1, NSColor(srgbRed: 0.90, green: 0.85, blue: 0.75, alpha: 1)),
            ])
        return Maps(
            albedo: albedo, roughness: TextureKit.grayscale(mix, low: 0.78, high: 0.95),
            normal: TextureKit.normalMap(mix, strength: 2.2))
    }

    private static func makeWood(seed: UInt64, bands: Int, stops: [(Float, NSColor)]) -> Maps {
        let wood = Field.wood(size: 512, bands: bands, seed: seed)
        return Maps(
            albedo: TextureKit.colorRamp(wood, stops: stops),
            roughness: TextureKit.grayscale(wood, low: 0.5, high: 0.72),
            normal: TextureKit.normalMap(wood, strength: 1.0))
    }

    /// 1024 px hero: 16 planks of 0.14 m each way over 2.24 m, planks run along X. Every plank has two
    /// butt joints per tile and continuous grain across the tile edge, so the tile repeats without seams.
    private static func makeFloor() -> Maps {
        let size = 1024
        let plankCount = 16
        let plankPixels = size / plankCount
        let wood = Field.wood(size: 512, bands: 16, seed: 31)
        var random = SeededRandom(seed: 77)
        var color = Field(width: size, height: size)
        var height = Field(width: size, height: size)
        var rough = Field(width: size, height: size)
        for plank in 0..<plankCount {
            let joint1 = 80 + Int(random.unit() * 400)
            let joint2 = min(size - 80, joint1 + 260 + Int(random.unit() * 300))
            // Segment 0 wraps around the tile edge (one plank), segment 1 sits between the joints.
            let tones: [Float] = [0.78 + 0.34 * random.unit(), 0.78 + 0.34 * random.unit()]
            let offsetX = [Int(random.unit() * 512), Int(random.unit() * 512)]
            let offsetY = [Int(random.unit() * 512), Int(random.unit() * 512)]
            for localY in 0..<plankPixels {
                let y = plank * plankPixels + localY
                let edge = min(localY, plankPixels - 1 - localY)
                for x in 0..<size {
                    let segment = (x >= joint1 && x < joint2) ? 1 : 0
                    let sx = (x / 2 + offsetX[segment]) % 512
                    let sy = (localY + offsetY[segment]) % 512
                    let grain = wood[sx, sy]
                    var tone = (0.42 + 0.5 * grain) * tones[segment]
                    var h = grain * 0.5
                    var r: Float = 0.62 - 0.25 * grain
                    if edge < 2 || x == joint1 || x == joint1 + 1 || x == joint2 || x == joint2 + 1 {
                        tone *= 0.2
                        h = 0
                        r = 0.9
                    }
                    let index = y * size + x
                    color.values[index] = min(1, tone)
                    height.values[index] = h
                    rough.values[index] = r
                }
            }
        }
        let albedo = TextureKit.colorRamp(
            color,
            stops: [
                (0, NSColor(srgbRed: 0.16, green: 0.11, blue: 0.08, alpha: 1)),
                (0.30, NSColor(srgbRed: 0.46, green: 0.34, blue: 0.23, alpha: 1)),
                (0.62, NSColor(srgbRed: 0.66, green: 0.52, blue: 0.37, alpha: 1)),
                (1, NSColor(srgbRed: 0.80, green: 0.67, blue: 0.50, alpha: 1)),
            ])
        return Maps(
            albedo: albedo, roughness: TextureKit.grayscale(rough, low: 0.3, high: 0.8),
            normal: TextureKit.normalMap(height, strength: 1.2))
    }

    /// Plain weave, 512 px = 0.32 m of rug when tiled by the caller.
    private static func makeWeave() -> Maps {
        let size = 512
        let cell = 8
        let noise = Field.noise(size: size, cellsX: 6, cellsY: 6, octaves: 3, seed: 201)
        let slub = Field.noise(size: size, cellsX: 2, cellsY: 64, octaves: 2, seed: 203)
        var threads = Field(width: size, height: size)
        for y in 0..<size {
            for x in 0..<size {
                let cx = x / cell
                let cy = y / cell
                let lx = Float(x % cell) / Float(cell)
                let ly = Float(y % cell) / Float(cell)
                let warpOver = (cx + cy) % 2 == 0
                // Rounded thread profile across the thread, brighter on top.
                let profile = warpOver ? sin(.pi * lx) : sin(.pi * ly)
                let along = warpOver ? slub[x, y] : slub[y, x]
                threads.values[y * size + x] = min(1, max(0, 0.55 * profile + 0.25 * along + 0.2 * noise[x, y]))
            }
        }
        let albedo = TextureKit.colorRamp(
            threads,
            stops: [
                (0, NSColor(srgbRed: 0.50, green: 0.40, blue: 0.29, alpha: 1)),
                (0.6, NSColor(srgbRed: 0.76, green: 0.66, blue: 0.51, alpha: 1)),
                (1, NSColor(srgbRed: 0.88, green: 0.80, blue: 0.65, alpha: 1)),
            ])
        return Maps(
            albedo: albedo, roughness: TextureKit.grayscale(threads.map { 1 - $0 * 0.12 }, low: 0.8, high: 1.0),
            normal: TextureKit.normalMap(threads, strength: 3.0))
    }

    /// Fine linen: speaker cloth, curtain.
    private static func makeFabric() -> Maps {
        let size = 512
        let cell = 4
        let noise = Field.noise(size: size, cellsX: 8, cellsY: 8, octaves: 3, seed: 301)
        var threads = Field(width: size, height: size)
        for y in 0..<size {
            for x in 0..<size {
                let over = ((x / cell) + (y / cell)) % 2 == 0
                let lx = Float(x % cell) / Float(cell)
                let ly = Float(y % cell) / Float(cell)
                let profile = over ? sin(.pi * lx) : sin(.pi * ly)
                threads.values[y * size + x] = min(1, 0.6 * profile + 0.4 * noise[x, y])
            }
        }
        let albedo = TextureKit.colorRamp(
            threads,
            stops: [
                (0, NSColor(srgbRed: 0.80, green: 0.76, blue: 0.68, alpha: 1)),
                (1, NSColor(srgbRed: 0.97, green: 0.95, blue: 0.90, alpha: 1)),
            ])
        return Maps(
            albedo: albedo, roughness: TextureKit.grayscale(threads, low: 0.85, high: 1),
            normal: TextureKit.normalMap(threads, strength: 2.0))
    }

    private static func makeLeaf() -> Maps {
        let size = 256
        let noise = Field.noise(size: size, cellsX: 4, cellsY: 8, octaves: 3, seed: 401)
        // Veins: a midrib down the middle (u = 0.5) with angled side veins.
        var veins = Field(width: size, height: size)
        for y in 0..<size {
            for x in 0..<size {
                let u = Float(x) / Float(size) - 0.5
                let v = Float(y) / Float(size)
                let mid = max(0, 1 - abs(u) * 60)
                let phase = (v * 11 - abs(u) * 5).truncatingRemainder(dividingBy: 1)
                let side = max(0, 1 - abs(phase - 0.5) * 18) * (1 - min(1, abs(u) * 2.2))
                veins.values[y * size + x] = min(1, mid + 0.55 * side)
            }
        }
        let tone = noise.combined(with: veins) { n, vein in min(1, 0.35 + 0.35 * n + 0.45 * vein) }
        let albedo = TextureKit.colorRamp(
            tone,
            stops: [
                (0, NSColor(srgbRed: 0.07, green: 0.20, blue: 0.07, alpha: 1)),
                (0.55, NSColor(srgbRed: 0.14, green: 0.34, blue: 0.10, alpha: 1)),
                (1, NSColor(srgbRed: 0.45, green: 0.58, blue: 0.22, alpha: 1)),
            ])
        let height = veins.combined(with: noise) { $0 * 0.8 + $1 * 0.15 }
        return Maps(
            albedo: albedo, roughness: TextureKit.grayscale(veins, low: 0.38, high: 0.55),
            normal: TextureKit.normalMap(height, strength: 1.8))
    }

    private static func makeGlaze() -> Maps {
        let noise = Field.noise(size: 256, cellsX: 5, cellsY: 5, octaves: 3, seed: 501)
        let albedo = TextureKit.colorRamp(
            noise,
            stops: [
                (0, NSColor(srgbRed: 0.72, green: 0.34, blue: 0.22, alpha: 1)),
                (1, NSColor(srgbRed: 0.84, green: 0.48, blue: 0.31, alpha: 1)),
            ])
        return Maps(
            albedo: albedo, roughness: TextureKit.grayscale(noise, low: 0.16, high: 0.32),
            normal: TextureKit.normalMap(noise, strength: 0.6))
    }

    private static func makeSky() -> CGImage {
        TextureKit.draw(width: 256, height: 256) { context in
            let top = NSColor(srgbRed: 0.50, green: 0.72, blue: 0.96, alpha: 1)
            let low = NSColor(srgbRed: 0.97, green: 0.96, blue: 0.90, alpha: 1)
            let gradient = CGGradient(
                colorsSpace: TextureKit.sRGB, colors: [low.cgColor, top.cgColor] as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
            // Soft blurred tree masses at the bottom.
            var random = SeededRandom(seed: 601)
            for _ in 0..<26 {
                let x = CGFloat(random.unit()) * 256
                let y = CGFloat(random.unit()) * 80
                let radius = 28 + CGFloat(random.unit()) * 40
                let green = NSColor(
                    srgbRed: 0.30 + 0.2 * CGFloat(random.unit()), green: 0.45 + 0.2 * CGFloat(random.unit()),
                    blue: 0.25, alpha: 0.55)
                let blob = CGGradient(
                    colorsSpace: TextureKit.sRGB, colors: [green.cgColor, green.withAlphaComponent(0).cgColor] as CFArray,
                    locations: [0, 1])!
                context.drawRadialGradient(
                    blob, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y),
                    endRadius: radius, options: [])
            }
        }
    }

    /// An atlas of 8 record spine colours (a vertical strip per spine, 8 columns).
    private static func makeSpines() -> CGImage {
        let colors: [NSColor] = [
            NSColor(srgbRed: 0.80, green: 0.38, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.93, green: 0.82, blue: 0.55, alpha: 1),
            NSColor(srgbRed: 0.20, green: 0.33, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.86, green: 0.78, blue: 0.70, alpha: 1),
            NSColor(srgbRed: 0.45, green: 0.52, blue: 0.34, alpha: 1), NSColor(srgbRed: 0.15, green: 0.15, blue: 0.17, alpha: 1),
            NSColor(srgbRed: 0.76, green: 0.55, blue: 0.58, alpha: 1), NSColor(srgbRed: 0.30, green: 0.22, blue: 0.40, alpha: 1),
        ]
        return TextureKit.draw(width: 256, height: 128) { context in
            for (index, color) in colors.enumerated() {
                let rect = CGRect(x: CGFloat(index) * 32, y: 0, width: 32, height: 128)
                context.setFillColor(color.cgColor)
                context.fill(rect)
                // A title band and a thin stripe, so a spine reads as a printed spine.
                context.setFillColor(NSColor(white: 1, alpha: 0.78).cgColor)
                context.fill(CGRect(x: rect.minX + 11, y: 20, width: 10, height: 66))
                context.setFillColor(NSColor(white: 0, alpha: 0.35).cgColor)
                context.fill(CGRect(x: rect.minX, y: 100, width: 32, height: 4))
            }
        }
    }

    /// Three original abstract prints (warm palette).
    private static func makePrints() -> [CGImage] {
        func print(
            _ w: Int, _ h: Int, paper: NSColor, _ body: (CGContext, CGFloat, CGFloat) -> Void
        ) -> CGImage {
            TextureKit.draw(width: w, height: h) { context in
                context.setFillColor(paper.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: w, height: h))
                body(context, CGFloat(w), CGFloat(h))
            }
        }
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: 1).cgColor
        }
        let first = print(384, 512, paper: NSColor(srgbRed: 0.93, green: 0.88, blue: 0.78, alpha: 1)) { c, w, h in
            c.setFillColor(color(0.78, 0.36, 0.22))
            c.fillEllipse(in: CGRect(x: w * 0.18, y: h * 0.42, width: w * 0.64, height: w * 0.64))
            c.setFillColor(color(0.16, 0.27, 0.34))
            c.fill(CGRect(x: w * 0.10, y: h * 0.12, width: w * 0.80, height: h * 0.16))
            c.setFillColor(color(0.93, 0.78, 0.45))
            c.fillEllipse(in: CGRect(x: w * 0.52, y: h * 0.22, width: w * 0.26, height: w * 0.26))
        }
        let second = print(384, 384, paper: NSColor(srgbRed: 0.88, green: 0.90, blue: 0.84, alpha: 1)) { c, w, h in
            c.setFillColor(color(0.37, 0.48, 0.33))
            c.addArc(center: CGPoint(x: w * 0.5, y: h * 0.18), radius: w * 0.42, startAngle: 0, endAngle: .pi, clockwise: false)
            c.fillPath()
            c.setStrokeColor(color(0.88, 0.58, 0.40))
            c.setLineWidth(w * 0.05)
            for index in 0..<3 {
                let r = w * (0.16 + 0.1 * CGFloat(index))
                c.addArc(center: CGPoint(x: w * 0.5, y: h * 0.18), radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
                c.strokePath()
            }
            c.setFillColor(color(0.20, 0.20, 0.22))
            c.fillEllipse(in: CGRect(x: w * 0.68, y: h * 0.66, width: w * 0.14, height: w * 0.14))
        }
        let third = print(256, 320, paper: NSColor(srgbRed: 0.95, green: 0.91, blue: 0.84, alpha: 1)) { c, w, h in
            let tones = [color(0.80, 0.55, 0.36), color(0.55, 0.62, 0.52), color(0.23, 0.30, 0.38), color(0.90, 0.72, 0.50)]
            for (index, tone) in tones.enumerated() {
                c.setFillColor(tone)
                let x = w * (0.12 + 0.19 * CGFloat(index))
                c.fill(CGRect(x: x, y: h * 0.14, width: w * 0.15, height: h * (0.32 + 0.14 * CGFloat((index * 3) % 4))))
            }
        }
        return [first, second, third]
    }
}
