// After Hours: every material of the night room, all PBR, all generated in code.
import AppKit
import SceneKit

enum AfterHoursMaterials {
    static let size = 512

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    // MARK: Wood and lacquer

    /// Dark lacquered wood. Grain runs along U. `tiling` repeats the 512 px tile.
    static func lacquer(
        _ name: String, seed: UInt64, dark: NSColor, light: NSColor, roughness: ClosedRange<Float>,
        tiling: (u: Float, v: Float)
    ) -> SCNMaterial {
        let key = "ah.lacquer.\(seed).\(dark).\(light).\(roughness)"
        let maps: [CGImage] = TextureCache.value(key) {
            let grain = Field.wood(size: size, bands: 7, seed: seed)
            return [
                TextureKit.colorRamp(grain, stops: [(0, dark), (1, light)]),
                TextureKit.grayscale(grain.map { 1 - $0 }, low: roughness.lowerBound, high: roughness.upperBound),
                TextureKit.normalMap(grain, strength: 1.4),
            ]
        }
        let (albedo, rough, normal) = (maps[0], maps[1], maps[2])
        return PBR.material(
            name, albedo: albedo, roughness: rough, metalness: 0.0, normal: normal, normalIntensity: 0.6,
            tiling: tiling)
    }

    static func floor() -> SCNMaterial {
        lacquer(
            "ah.floor", seed: 11, dark: rgb(0.022, 0.015, 0.012), light: rgb(0.075, 0.048, 0.032),
            roughness: 0.28...0.55, tiling: (3, 5))
    }

    static func sideboard() -> SCNMaterial {
        lacquer(
            "ah.sideboard", seed: 29, dark: rgb(0.035, 0.018, 0.010), light: rgb(0.17, 0.085, 0.040),
            roughness: 0.22...0.42, tiling: (2, 1))
    }

    static func sideboardTop() -> SCNMaterial {
        lacquer(
            "ah.sideboardTop", seed: 31, dark: rgb(0.040, 0.021, 0.012), light: rgb(0.20, 0.10, 0.045),
            roughness: 0.16...0.32, tiling: (2, 1))
    }

    // MARK: Walls

    /// Deep bottle-green plaster, a little lighter where the noise lifts.
    static func plaster(name: String, tiling: (u: Float, v: Float) = (2, 1)) -> SCNMaterial {
        let maps: [CGImage] = TextureCache.value("ah.plaster") {
            let broad = Field.noise(size: size, cellsX: 3, cellsY: 3, octaves: 5, seed: 71)
            let fine = Field.noise(size: size, cellsX: 40, cellsY: 40, octaves: 2, seed: 72)
            let height = broad.combined(with: fine) { 0.7 * $0 + 0.3 * $1 }
            return [
                TextureKit.colorRamp(
                    height,
                    stops: [(0, rgb(0.022, 0.050, 0.048)), (0.5, rgb(0.040, 0.082, 0.078)), (1, rgb(0.062, 0.115, 0.105))]),
                TextureKit.grayscale(fine, low: 0.72, high: 0.95),
                TextureKit.normalMap(fine.combined(with: broad) { 0.6 * $0 + 0.4 * $1 }, strength: 1.6),
            ]
        }
        let (albedo, rough, normal) = (maps[0], maps[1], maps[2])
        return PBR.material(
            name, albedo: albedo, roughness: rough, normal: normal, normalIntensity: 0.25, tiling: tiling)
    }

    static func ceiling() -> SCNMaterial {
        PBR.material("ah.ceiling", albedo: rgb(0.03, 0.04, 0.045), roughness: 0.9)
    }

    static func trim() -> SCNMaterial {
        PBR.material("ah.trim", albedo: rgb(0.05, 0.065, 0.065), roughness: 0.45)
    }

    // MARK: Metal, glass, ceramic

    static func brass(_ name: String = "ah.brass") -> SCNMaterial {
        let maps: [CGImage] = TextureCache.value("ah.brass") {
            let streak = Field.noise(size: size, cellsX: 2, cellsY: 64, octaves: 3, seed: 91)
            return [TextureKit.grayscale(streak, low: 0.26, high: 0.46), TextureKit.normalMap(streak, strength: 0.6)]
        }
        let (rough, normal) = (maps[0], maps[1])
        return PBR.material(
            name, albedo: rgb(0.86, 0.62, 0.30), roughness: rough, metalness: 1.0, normal: normal,
            normalIntensity: 0.4)
    }

    static func darkMetal(_ name: String = "ah.darkMetal") -> SCNMaterial {
        let rough = TextureCache.image("ah.darkMetal") {
            TextureKit.grayscale(Field.noise(size: size, cellsX: 2, cellsY: 80, octaves: 3, seed: 93), low: 0.30, high: 0.5)
        }
        return PBR.material(name, albedo: rgb(0.07, 0.07, 0.075), roughness: rough, metalness: 1.0)
    }

    static func ceramic() -> SCNMaterial {
        let maps: [CGImage] = TextureCache.value("ah.ceramic") {
            let speck = Field.noise(size: size, cellsX: 6, cellsY: 6, octaves: 4, seed: 95)
            return [
                TextureKit.colorRamp(
                    speck, stops: [(0, rgb(0.02, 0.10, 0.11)), (0.5, rgb(0.03, 0.17, 0.17)), (1, rgb(0.09, 0.26, 0.22))]),
                TextureKit.grayscale(speck, low: 0.10, high: 0.22),
            ]
        }
        return PBR.material(
            "ah.ceramic", albedo: maps[0], roughness: maps[1],
            metalness: 0.0, tiling: (2, 2))
    }

    static func glass(_ name: String, tint: NSColor, opacity: CGFloat) -> SCNMaterial {
        // Nearly black albedo: the glass shows reflections and highlights, not a lit body colour.
        let body = (tint.blended(withFraction: 0.9, of: .black) ?? tint).withAlphaComponent(opacity)
        let material = PBR.material(name, albedo: body, roughness: 0.05, metalness: 0.0)
        material.transparencyMode = .aOne
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        material.blendMode = .alpha
        return material
    }

    static func liquid() -> SCNMaterial {
        PBR.material(
            "ah.liquid", albedo: rgb(0.62, 0.30, 0.06), roughness: 0.08, emission: rgb(0.30, 0.12, 0.02))
    }

    // MARK: Lamp

    /// Linen shade: lit from inside, so the emission carries the colour. Brighter near the bottom.
    static func shade() -> SCNMaterial {
        let albedo = TextureCache.image("ah.shade.albedo") {
            let weave = Field.noise(size: size, cellsX: 90, cellsY: 90, octaves: 2, seed: 97)
            let slow = Field.noise(size: size, cellsX: 4, cellsY: 3, octaves: 3, seed: 98)
            return TextureKit.colorRamp(
                weave.combined(with: slow) { 0.6 * $0 + 0.4 * $1 },
                stops: [(0, rgb(0.50, 0.36, 0.20)), (1, rgb(0.88, 0.70, 0.46))])
        }
        let emission = TextureCache.image("ah.shade.emission") { TextureKit.draw(width: 128, height: 256) { context in
            let colors = [rgb(1.0, 0.72, 0.38).cgColor, rgb(0.95, 0.56, 0.22).cgColor, rgb(0.72, 0.36, 0.12).cgColor]
            let gradient = CGGradient(
                colorsSpace: TextureKit.sRGB, colors: colors as CFArray, locations: [0, 0.55, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
        } }
        let material = PBR.material(
            "ah.shade", albedo: albedo, roughness: 0.9, emission: emission)
        material.emission.intensity = 3.4
        material.isDoubleSided = true
        return material
    }

    // MARK: Fabric and paper

    static func record(spine color: NSColor) -> SCNMaterial {
        PBR.material("ah.recordSleeve", albedo: color, roughness: 0.82)
    }

    static func blind() -> SCNMaterial {
        let maps: [CGImage] = TextureCache.value("ah.blind") {
            let brush = Field.noise(size: size, cellsX: 2, cellsY: 48, octaves: 3, seed: 101)
            return [
                TextureKit.colorRamp(brush, stops: [(0, rgb(0.05, 0.06, 0.07)), (1, rgb(0.10, 0.115, 0.125))]),
                TextureKit.grayscale(brush, low: 0.35, high: 0.6),
            ]
        }
        return PBR.material(
            "ah.blind", albedo: maps[0], roughness: maps[1],
            metalness: 0.6, tiling: (1, 1))
    }

    // MARK: Emissives

    static func glow(_ name: String, color: NSColor, intensity: CGFloat) -> SCNMaterial {
        let material = PBR.material(name, albedo: color.blended(withFraction: 0.7, of: .black) ?? color, roughness: 0.3, emission: color)
        material.emission.intensity = intensity
        return material
    }

    // MARK: Pictures

    /// Abstract canvas with warm and teal fields. Original, no real artwork.
    static func canvas(size pixels: CGSize) -> SCNMaterial {
        let image = TextureCache.image("ah.canvas.\(Int(pixels.width))x\(Int(pixels.height))") { TextureKit.draw(width: Int(pixels.width), height: Int(pixels.height)) { context in
            let w = pixels.width
            let h = pixels.height
            context.setFillColor(rgb(0.10, 0.12, 0.12).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let blocks: [(CGRect, NSColor)] = [
                (CGRect(x: w * 0.08, y: h * 0.50, width: w * 0.58, height: h * 0.40), rgb(0.55, 0.22, 0.10)),
                (CGRect(x: w * 0.30, y: h * 0.10, width: w * 0.60, height: h * 0.34), rgb(0.08, 0.34, 0.36)),
                (CGRect(x: w * 0.58, y: h * 0.52, width: w * 0.30, height: h * 0.34), rgb(0.80, 0.62, 0.30)),
                (CGRect(x: w * 0.10, y: h * 0.12, width: w * 0.16, height: h * 0.30), rgb(0.20, 0.16, 0.30)),
            ]
            for (rect, color) in blocks {
                context.setFillColor(color.cgColor)
                context.fill(rect)
            }
            context.setStrokeColor(rgb(0.9, 0.85, 0.7).cgColor)
            context.setLineWidth(h * 0.012)
            context.strokeEllipse(in: CGRect(x: w * 0.38, y: h * 0.30, width: w * 0.30, height: w * 0.30))
        } }
        return PBR.material("ah.canvas", albedo: image, roughness: 0.38)
    }

    // MARK: City

    /// Out-of-focus city glow: a navy haze with a field of soft discs of light.
    static func city() -> CGImage {
        TextureCache.image("ah.city") { makeCity() }
    }

    private static func makeCity() -> CGImage {
        let width = 1536
        let height = 864
        var random = SeededRandom(seed: 2026)
        let hazeColors: [CGColor] = [
            rgb(0.015, 0.020, 0.040).cgColor, rgb(0.030, 0.040, 0.085).cgColor,
            rgb(0.090, 0.060, 0.110).cgColor, rgb(0.14, 0.085, 0.085).cgColor,
        ]
        let amber = rgb(1.00, 0.66, 0.24)
        let cream = rgb(1.00, 0.80, 0.50)
        let cyan = rgb(0.25, 0.85, 1.00)
        let magenta = rgb(1.00, 0.22, 0.62)
        let white = rgb(1.00, 0.97, 0.92)
        let palette: [(NSColor, Float)] = [(amber, 0.38), (cream, 0.20), (cyan, 0.16), (magenta, 0.08), (white, 0.18)]
        return TextureKit.draw(width: width, height: height) { context in
            let haze = CGGradient(
                colorsSpace: TextureKit.sRGB, colors: hazeColors as CFArray, locations: [1, 0.55, 0.22, 0.0])!
            context.drawLinearGradient(haze, start: CGPoint(x: 0, y: CGFloat(height)), end: .zero, options: [])
            context.setBlendMode(.plusLighter)
            for index in 0..<1500 {
                var roll = random.unit()
                var color = palette[0].0
                for (candidate, weight) in palette {
                    if roll < weight {
                        color = candidate
                        break
                    }
                    roll -= weight
                }
                let x = CGFloat(random.unit()) * CGFloat(width)
                // Denser in the lower band so the lights read as a distant district.
                let band = CGFloat(powf(random.unit(), 1.6))
                let y = CGFloat(height) * (0.04 + 0.78 * band)
                let big = index % 40 == 0
                let radius: CGFloat = big ? CGFloat(14 + random.unit() * 16) : CGFloat(3 + powf(random.unit(), 2) * 9)
                let strength: CGFloat = big ? 0.30 : CGFloat(0.30 + random.unit() * 0.5)
                let stops: [CGColor] = [
                    color.withAlphaComponent(strength).cgColor,
                    color.withAlphaComponent(strength * 0.85).cgColor,
                    color.withAlphaComponent(0).cgColor,
                ]
                let gradient = CGGradient(colorsSpace: TextureKit.sRGB, colors: stops as CFArray, locations: [0, 0.62, 1])!
                let center = CGPoint(x: x, y: y)
                context.drawRadialGradient(
                    gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
            }
            context.setBlendMode(.normal)
        }
    }

    // MARK: Environment

    static func environment() -> CGImage {
        TextureCache.image("ah.environment") { makeEnvironment() }
    }

    private static func makeEnvironment() -> CGImage {
        TextureKit.environment(
            width: 1024,
            zenith: rgb(0.012, 0.016, 0.022), horizon: rgb(0.020, 0.024, 0.030), ground: rgb(0.010, 0.008, 0.007),
            lights: [
                EnvironmentLight(azimuth: 55, elevation: 22, width: 60, height: 36, color: rgb(1.0, 0.62, 0.28)),
                EnvironmentLight(azimuth: -75, elevation: 28, width: 70, height: 44, color: rgb(0.28, 0.62, 0.95)),
                EnvironmentLight(azimuth: 170, elevation: 14, width: 80, height: 22, color: rgb(0.95, 0.25, 0.60)),
                EnvironmentLight(azimuth: 10, elevation: 68, width: 90, height: 24, color: rgb(0.70, 0.78, 0.95)),
                EnvironmentLight(azimuth: -20, elevation: 8, width: 44, height: 14, color: rgb(0.95, 0.85, 0.7)),
            ])
    }
}
