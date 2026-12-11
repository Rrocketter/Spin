// PACKAGE: turntable. Textures and materials built once and shared by every rig.
import AppKit
import SceneKit

enum TurntableAssets {
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { TurntableKit.srgb(r, g, b) }

    // MARK: Wood and metal

    private static let woodField = Field.wood(size: 512, bands: 8, seed: 41)

    static let wood: SCNMaterial = {
        let albedo = TextureKit.colorRamp(
            woodField,
            stops: [
                (0, rgb(0.20, 0.095, 0.045)), (0.45, rgb(0.37, 0.19, 0.095)),
                (0.75, rgb(0.50, 0.30, 0.16)), (1, rgb(0.62, 0.40, 0.23)),
            ])
        let material = PBR.material(
            "turntable.wood", albedo: albedo,
            roughness: TextureKit.grayscale(woodField, low: 0.34, high: 0.52),
            normal: TextureKit.normalMap(woodField, strength: 0.7), normalIntensity: 0.6)
        return material
    }()

    private static let machining: Field = Field.noise(size: 256, cellsX: 2, cellsY: 90, octaves: 2, seed: 7)

    static let aluminium: SCNMaterial = PBR.material(
        "turntable.aluminium", albedo: rgb(0.80, 0.81, 0.82),
        roughness: TextureKit.grayscale(machining, low: 0.22, high: 0.42), metalness: 1.0,
        normal: TextureKit.normalMap(machining, strength: 0.4), normalIntensity: 0.5)

    static let satinAluminium = PBR.material(
        "turntable.satin", albedo: rgb(0.74, 0.75, 0.77), roughness: 0.34, metalness: 1.0)

    static let chrome = PBR.material("turntable.chrome", albedo: rgb(0.93, 0.93, 0.94), roughness: 0.1, metalness: 1.0)

    static let plate: SCNMaterial = {
        let grain = Field.noise(size: 256, cellsX: 2, cellsY: 120, octaves: 2, seed: 19)
        return PBR.material(
            "turntable.plate", albedo: rgb(0.075, 0.078, 0.085),
            roughness: TextureKit.grayscale(grain, low: 0.30, high: 0.46), metalness: 0.75,
            normal: TextureKit.normalMap(grain, strength: 0.25), normalIntensity: 0.4)
    }()

    static let rubber = PBR.material("turntable.rubber", albedo: rgb(0.03, 0.03, 0.032), roughness: 0.85)
    static let blackMetal = PBR.material("turntable.blackMetal", albedo: rgb(0.05, 0.05, 0.055), roughness: 0.38, metalness: 0.85)
    static let felt: SCNMaterial = {
        let fibre = Field.noise(size: 256, cellsX: 64, cellsY: 64, octaves: 2, seed: 23)
        return PBR.material(
            "turntable.felt", albedo: rgb(0.075, 0.075, 0.08), roughness: 0.97,
            normal: TextureKit.normalMap(fibre, strength: 0.5), normalIntensity: 0.5, tiling: (3, 3))
    }()
    static let accent = PBR.material("turntable.accent", albedo: rgb(0.86, 0.36, 0.12), roughness: 0.5, metalness: 0.2)
    static let cartridge = PBR.material("turntable.cartridge", albedo: rgb(0.04, 0.04, 0.045), roughness: 0.45, metalness: 0.1)
    static let paperEdge = PBR.material("turntable.labelEdge", albedo: rgb(0.85, 0.82, 0.74), roughness: 0.8)
    static let vinylBlack = PBR.material("turntable.vinylSide", albedo: rgb(0.02, 0.02, 0.022), roughness: 0.25)

    // MARK: Vinyl

    private static let grooveSize = 1024
    private static let grooveMaps: (height: Field, roughness: Field) = {
        let n = grooveSize
        var height = Field(width: n, height: n, fill: 0.5)
        var rough = Field(width: n, height: n, fill: 0.2)
        let radius = Float(RigMetrics.recordRadius)
        let half = Float(n) / 2
        let metresPerPixel = radius / half
        let gaps: [Float] = [0.1320, 0.1175, 0.1020, 0.0880, 0.0750]
        func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
            let t = max(0, min(1, (x - a) / (b - a)))
            return t * t * (3 - 2 * t)
        }
        for y in 0..<n {
            for x in 0..<n {
                let dx = Float(x) + 0.5 - half
                let dy = Float(y) + 0.5 - half
                let pixels = (dx * dx + dy * dy).squareRoot()
                let rho = pixels * metresPerPixel
                var amplitude: Float = 0
                var pitch: Float = 3.0
                if rho <= 0.1495 && rho > 0.1465 {
                    amplitude = 0.55; pitch = 5.5 // lead-in
                } else if rho <= 0.1465 && rho > 0.0615 {
                    amplitude = 0.5 * (0.85 + 0.15 * sin(rho * 210))
                    for gap in gaps { amplitude *= smoothstep(0.0004, 0.0010, abs(rho - gap)) }
                } else if rho <= 0.0615 && rho > 0.0575 {
                    amplitude = 0.45; pitch = 6.5 // run-out
                }
                let phase = pixels / pitch * 2 * .pi
                height.values[y * n + x] = 0.5 + 0.5 * amplitude * sin(phase)
                rough.values[y * n + x] = amplitude > 0.05 ? 0.24 - 0.04 * amplitude : 0.10
            }
        }
        return (height, rough)
    }()

    static let record: SCNMaterial = {
        let maps = grooveMaps
        return PBR.material(
            "turntable.vinyl", albedo: rgb(0.012, 0.012, 0.014),
            roughness: TextureKit.grayscale(maps.roughness),
            normal: TextureKit.normalMap(maps.height, strength: 0.55), normalIntensity: 1.0)
    }()

    /// Light streaks across the grooves: two bow-tie lobes whose axes follow the
    /// half-vector between a key light (front left) and the camera, plus a weaker
    /// one for a rim light. Because the grooves are circular the lobes stay put
    /// while the record turns, so this is drawn on a fixed overlay disc.
    static let streakImage: CGImage = {
        let size = 512
        let radius = Float(RigMetrics.recordRadius)
        let lobes: [(axis: Float, width: Float, level: Float, tint: SIMD3<Float>)] = [
            (-0.20, 0.34, 1.0, SIMD3(1.0, 0.96, 0.90)),
            (1.45, 0.30, 0.45, SIMD3(0.75, 0.86, 1.0)),
        ]
        return TextureKit.draw(width: size, height: size) { context in
            guard let data = context.data else { return }
            let pixels = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
            let half = Float(size) / 2
            for y in 0..<size {
                for x in 0..<size {
                    let dx = Float(x) + 0.5 - half
                    let dy = Float(y) + 0.5 - half
                    let rho = (dx * dx + dy * dy).squareRoot() / half * radius
                    var value = SIMD3<Float>(0, 0, 0)
                    let inner = min(1, max(0, (rho - 0.056) / 0.03))
                    let outer = min(1, max(0, (0.1490 - rho) / 0.012))
                    if inner > 0 && outer > 0 {
                        let azimuth = atan2(dx, dy)  // from +Z toward +X; image y runs toward +Z
                        let streak = 0.72 + 0.28 * sin(rho * 520 + sin(rho * 97) * 2)
                        for lobe in lobes {
                            let c = min(1, abs(cos(azimuth - lobe.axis)))
                            let delta = acos(c)
                            let weight = exp(-(delta / lobe.width) * (delta / lobe.width))
                            value += lobe.tint * (lobe.level * weight * streak * inner * outer)
                        }
                    }
                    let index = (y * size + x) * 4
                    pixels[index] = UInt8(max(0, min(255, value.x * 255)))
                    pixels[index + 1] = UInt8(max(0, min(255, value.y * 255)))
                    pixels[index + 2] = UInt8(max(0, min(255, value.z * 255)))
                    pixels[index + 3] = 255
                }
            }
        }
    }()

    static let streaks: SCNMaterial = {
        let material = SCNMaterial()
        material.name = "turntable.streaks"
        material.lightingModel = .constant
        material.diffuse.contents = streakImage
        material.diffuse.mipFilter = .linear
        material.blendMode = .add
        material.writesToDepthBuffer = false
        material.isDoubleSided = false
        // Additive alpha would paint opaque black corners in transparent mode.
        material.colorBufferWriteMask = [.red, .green, .blue]
        material.diffuse.intensity = 0.55
        return material
    }()

    // MARK: Paper and card

    private static let paperField = Field.noise(size: 512, cellsX: 64, cellsY: 64, octaves: 3, seed: 53)

    private static func paperImage(light: NSColor, dark: NSColor) -> CGImage {
        TextureKit.colorRamp(paperField, stops: [(0, dark), (1, light)])
    }

    /// Inner paper sleeve with a round cut-out in the middle.
    static let plainSleeve: CGImage = {
        let size = 512
        let paper = paperImage(light: rgb(0.93, 0.915, 0.87), dark: rgb(0.86, 0.84, 0.79))
        return TextureKit.draw(width: size, height: size) { context in
            context.draw(paper, in: CGRect(x: 0, y: 0, width: size, height: size))
            let centre = CGPoint(x: size / 2, y: size / 2)
            let hole = CGFloat(size) * 0.165
            // Soft fold shadow along the slot edge.
            context.setFillColor(NSColor(white: 0, alpha: 0.05).cgColor)
            context.fill(CGRect(x: 0, y: CGFloat(size) - 7, width: CGFloat(size), height: 7))
            context.setFillColor(NSColor(white: 0.30, alpha: 1).cgColor)
            context.fillEllipse(in: CGRect(x: centre.x - hole, y: centre.y - hole, width: hole * 2, height: hole * 2))
            let shade = CGGradient(
                colorsSpace: TextureKit.sRGB,
                colors: [NSColor(white: 0.42, alpha: 1).cgColor, NSColor(white: 0.16, alpha: 1).cgColor] as CFArray,
                locations: [0, 1])!
            context.saveGState()
            context.addEllipse(in: CGRect(x: centre.x - hole + 3, y: centre.y - hole + 3, width: (hole - 3) * 2, height: (hole - 3) * 2))
            context.clip()
            context.drawRadialGradient(
                shade, startCenter: CGPoint(x: centre.x, y: centre.y + hole * 0.5), startRadius: 0, endCenter: centre,
                endRadius: hole, options: [.drawsAfterEndLocation])
            context.restoreGState()
        }
    }()

    static let sleeveBackImage: CGImage = {
        let size = 512
        let card = paperImage(light: rgb(0.90, 0.88, 0.83), dark: rgb(0.82, 0.80, 0.75))
        return TextureKit.draw(width: size, height: size) { context in
            let s = CGFloat(size)
            context.draw(card, in: CGRect(x: 0, y: 0, width: s, height: s))
            context.setFillColor(rgb(0.10, 0.12, 0.14).cgColor)
            context.fill(CGRect(x: 36, y: s - 98, width: 250, height: 26))
            context.setFillColor(rgb(0.78, 0.30, 0.12).cgColor)
            context.fill(CGRect(x: 36, y: s - 120, width: 90, height: 8))
            context.setFillColor(NSColor(white: 0.2, alpha: 0.75).cgColor)
            var random = SeededRandom(seed: 5)
            for row in 0..<14 {
                let width = 150 + CGFloat(random.unit()) * 190
                context.fill(CGRect(x: 36, y: s - 170 - CGFloat(row) * 18, width: width, height: 6))
            }
            // Barcode-like block, drawn as plain bars.
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: s - 168, y: 34, width: 130, height: 70))
            context.setFillColor(NSColor.black.cgColor)
            var x = s - 160
            while x < s - 46 {
                let w = 1 + CGFloat(random.unit() * 3.4)
                context.fill(CGRect(x: x, y: 40, width: w, height: 58))
                x += w + 1.5 + CGFloat(random.unit() * 3)
            }
            context.setStrokeColor(rgb(0.10, 0.12, 0.14).cgColor)
            context.setLineWidth(3)
            context.strokeEllipse(in: CGRect(x: 38, y: 38, width: 42, height: 42))
            context.strokeEllipse(in: CGRect(x: 48, y: 48, width: 22, height: 22))
        }
    }()

    static let sleeveBack = PBR.material("turntable.sleeveBack", albedo: sleeveBackImage, roughness: 0.62)
    static let sleeveEdge = PBR.material("turntable.sleeveEdge", albedo: rgb(0.80, 0.78, 0.72), roughness: 0.85)
    static let easelWood = PBR.material("turntable.easel", albedo: rgb(0.55, 0.37, 0.20), roughness: 0.55)

    // MARK: Label

    private static let labelSize = 512

    private static let labelLock = NSLock()
    private static var labelCache: [(id: String, image: CGImage)] = []
    private static let labelCacheLimit = 8

    /// `labelImage` kept for the last few covers, so a repeated cover (or a new rig
    /// for the same cover) draws nothing. Safe from two threads.
    static func cachedLabelImage(id: String?, cover: CGImage?) -> CGImage {
        guard let id, let cover else { return TextureCache.image("turntable.label.plain") { labelImage(cover: nil) } }
        labelLock.lock()
        if let index = labelCache.firstIndex(where: { $0.id == id }) {
            let hit = labelCache.remove(at: index)
            labelCache.append(hit)
            labelLock.unlock()
            return hit.image
        }
        labelLock.unlock()
        let made = labelImage(cover: cover)
        labelLock.lock()
        defer { labelLock.unlock() }
        labelCache.append((id, made))
        if labelCache.count > labelCacheLimit { labelCache.removeFirst(labelCache.count - labelCacheLimit) }
        return made
    }

    /// The label picture: the cover cropped to a circle, or a plain printed design.
    static func labelImage(cover: CGImage?) -> CGImage {
        let size = labelSize
        let s = CGFloat(size)
        return TextureKit.draw(width: size, height: size) { context in
            context.setFillColor(NSColor.black.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: s, height: s))
            context.saveGState()
            // The cylinder cap maps this texture transposed; undo it so the label matches the cover.
            context.translateBy(x: s / 2, y: s / 2)
            context.concatenate(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
            context.translateBy(x: -s / 2, y: -s / 2)
            context.addEllipse(in: CGRect(x: 0, y: 0, width: s, height: s))
            context.clip()
            if let cover {
                let w = CGFloat(cover.width), h = CGFloat(cover.height)
                let scale = max(s / w, s / h)
                context.draw(cover, in: CGRect(x: (s - w * scale) / 2, y: (s - h * scale) / 2, width: w * scale, height: h * scale))
            } else {
                context.setFillColor(rgb(0.90, 0.84, 0.66).cgColor)
                context.fill(CGRect(x: 0, y: 0, width: s, height: s))
                context.setFillColor(rgb(0.55, 0.16, 0.12).cgColor)
                context.fillEllipse(in: CGRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.88))
                context.setFillColor(rgb(0.92, 0.87, 0.70).cgColor)
                context.fillEllipse(in: CGRect(x: s * 0.10, y: s * 0.10, width: s * 0.80, height: s * 0.80))
                context.setStrokeColor(rgb(0.30, 0.20, 0.14).cgColor)
                context.setLineWidth(2)
                for ring in [0.24, 0.30, 0.36] as [CGFloat] {
                    context.strokeEllipse(in: CGRect(x: s * (0.5 - ring), y: s * (0.5 - ring), width: s * ring * 2, height: s * ring * 2))
                }
                context.setFillColor(rgb(0.30, 0.20, 0.14).cgColor)
                context.fill(CGRect(x: s * 0.30, y: s * 0.72, width: s * 0.40, height: 10))
                context.fill(CGRect(x: s * 0.36, y: s * 0.67, width: s * 0.28, height: 6))
                context.fill(CGRect(x: s * 0.33, y: s * 0.26, width: s * 0.34, height: 7))
            }
            // Spindle hole and a faint inner ring where the label meets the vinyl.
            context.setStrokeColor(NSColor(white: 0, alpha: 0.28).cgColor)
            context.setLineWidth(3)
            context.strokeEllipse(in: CGRect(x: s * 0.075, y: s * 0.075, width: s * 0.85, height: s * 0.85))
            context.restoreGState()
            context.setFillColor(NSColor(white: 0.03, alpha: 1).cgColor)
            let hole = s * 0.036
            context.fillEllipse(in: CGRect(x: s / 2 - hole, y: s / 2 - hole, width: hole * 2, height: hole * 2))
        }
    }

    // MARK: Studio

    static let environment: CGImage = TextureKit.environment(
        width: 1024, zenith: rgb(0.34, 0.35, 0.37), horizon: rgb(0.12, 0.12, 0.13), ground: rgb(0.30, 0.29, 0.28),
        lights: [
            EnvironmentLight(azimuth: -42, elevation: 38, width: 70, height: 46, color: rgb(1.0, 0.97, 0.92)),
            EnvironmentLight(azimuth: 28, elevation: 14, width: 55, height: 26, color: rgb(0.55, 0.57, 0.60)),
            EnvironmentLight(azimuth: 140, elevation: 28, width: 40, height: 22, color: rgb(0.70, 0.82, 1.0)),
            EnvironmentLight(azimuth: 0, elevation: 72, width: 90, height: 40, color: rgb(0.78, 0.78, 0.80)),
        ])

    static let paperNormal = TextureKit.normalMap(Field.noise(size: 512, cellsX: 96, cellsY: 96, octaves: 3, seed: 61), strength: 0.5)
    static let paperAlbedo = TextureKit.colorRamp(
        Field.noise(size: 512, cellsX: 8, cellsY: 8, octaves: 4, seed: 71),
        stops: [(0, rgb(0.81, 0.80, 0.78)), (1, rgb(0.85, 0.84, 0.82))])
}
