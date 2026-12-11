// CORE (owned by the architect). Do not edit in a package.
//
// Procedural texture primitives shared by all scenes. Everything is
// deterministic (seeded) and tileable, and nothing is loaded from disk.
// Keep generated maps at 512 px unless a hero surface really needs 1024:
// generation runs on the main thread inside a scene's `init()`.
import AppKit
import CoreGraphics

/// SplitMix64. Same seed, same sequence, on every run.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234_5678_9ABC_DEF1 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in 0..<1.
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
}

/// A 2D grid of scalars, row-major, nominally 0...1. Source for colour,
/// roughness and normal maps so that the three always line up.
struct Field {
    let width: Int
    let height: Int
    var values: [Float]

    init(width: Int, height: Int, fill: Float = 0) {
        self.width = width
        self.height = height
        values = [Float](repeating: fill, count: width * height)
    }

    /// Wrapping read, so neighbours across the edge tile correctly.
    subscript(x: Int, y: Int) -> Float {
        let wx = ((x % width) + width) % width
        let wy = ((y % height) + height) % height
        return values[wy * width + wx]
    }

    func map(_ transform: (Float) -> Float) -> Field {
        var copy = self
        copy.values = values.map(transform)
        return copy
    }

    /// Per-pixel combination of two fields of the same size.
    func combined(with other: Field, _ transform: (Float, Float) -> Float) -> Field {
        precondition(width == other.width && height == other.height)
        var copy = self
        for index in values.indices { copy.values[index] = transform(values[index], other.values[index]) }
        return copy
    }

    /// Tileable fractal value noise. `cellsX`/`cellsY` set the coarsest
    /// feature count across the image; unequal values stretch the noise
    /// (for example 2 x 48 gives long horizontal streaks).
    static func noise(size: Int, cellsX: Int, cellsY: Int, octaves: Int = 4, seed: UInt64) -> Field {
        var field = Field(width: size, height: size)
        var random = SeededRandom(seed: seed)
        var amplitude: Float = 1
        var total: Float = 0
        for octave in 0..<max(1, octaves) {
            let cx = max(1, cellsX << octave)
            let cy = max(1, cellsY << octave)
            var lattice = [Float](repeating: 0, count: cx * cy)
            for index in lattice.indices { lattice[index] = random.unit() }
            field.values.withUnsafeMutableBufferPointer { out in
                for y in 0..<size {
                    let fy = Float(y) / Float(size) * Float(cy)
                    let y0 = Int(fy) % cy
                    let y1 = (y0 + 1) % cy
                    var ty = fy - Float(Int(fy))
                    ty = ty * ty * (3 - 2 * ty)
                    for x in 0..<size {
                        let fx = Float(x) / Float(size) * Float(cx)
                        let x0 = Int(fx) % cx
                        let x1 = (x0 + 1) % cx
                        var tx = fx - Float(Int(fx))
                        tx = tx * tx * (3 - 2 * tx)
                        let top = lattice[y0 * cx + x0] * (1 - tx) + lattice[y0 * cx + x1] * tx
                        let bottom = lattice[y1 * cx + x0] * (1 - tx) + lattice[y1 * cx + x1] * tx
                        out[y * size + x] += (top * (1 - ty) + bottom * ty) * amplitude
                    }
                }
            }
            total += amplitude
            amplitude *= 0.5
        }
        return field.map { $0 / total }
    }

    /// Tileable wood grain running along X: growth bands across Y, bent by
    /// low-frequency noise, with fine fibre streaks. 0 = late (dark) wood.
    static func wood(size: Int, bands: Int = 9, seed: UInt64) -> Field {
        let warp = noise(size: size, cellsX: 2, cellsY: 3, octaves: 3, seed: seed)
        let fibre = noise(size: size, cellsX: 3, cellsY: 96, octaves: 3, seed: seed &+ 17)
        var field = Field(width: size, height: size)
        for y in 0..<size {
            for x in 0..<size {
                let index = y * size + x
                let v = Float(y) / Float(size) * Float(bands) + (warp.values[index] - 0.5) * 2.4
                let band = 0.5 + 0.5 * sin(v * 2 * .pi)
                field.values[index] = min(1, max(0, 0.62 * powf(band, 0.7) + 0.38 * fibre.values[index]))
            }
        }
        return field
    }
}

/// A soft light card painted into an environment map (see `TextureKit.environment`).
struct EnvironmentLight {
    /// Degrees around +Y in scene space, verified by render: 0 = +Z (the
    /// viewer's side, so it reflects in the front of objects), 90 = +X (right),
    /// 180 = -Z (behind the scene), -90 = -X (left).
    var azimuth: CGFloat
    /// Degrees above the horizon (-90...90).
    var elevation: CGFloat
    /// Angular size in degrees.
    var width: CGFloat
    var height: CGFloat
    var color: NSColor
}

/// Process-wide store for generated images. A scene build must not create new
/// images: it takes them from here (spec §8.1). Safe from two threads.
enum TextureCache {
    private static let lock = NSLock()
    private static var store: [String: Any] = [:]

    static var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return store.count
    }

    /// The cached value for `key`, made by `make` the first time. `make` runs
    /// outside the lock; if two threads race, the first stored value wins.
    static func value<T>(_ key: String, _ make: () -> T) -> T {
        lock.lock()
        if let hit = store[key] as? T {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let made = make()
        lock.lock()
        defer { lock.unlock() }
        if let hit = store[key] as? T { return hit }
        store[key] = made
        return made
    }

    static func image(_ key: String, _ make: () -> CGImage) -> CGImage {
        value(key, make)
    }
}

enum TextureKit {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Draw into a new sRGB bitmap with Core Graphics. Origin is bottom-left.
    /// `opaque == false` keeps an alpha channel.
    static func draw(width: Int, height: Int, opaque: Bool = true, _ body: (CGContext) -> Void) -> CGImage {
        let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: sRGB, bitmapInfo: alpha.rawValue)!
        context.interpolationQuality = .high
        body(context)
        return context.makeImage()!
    }

    /// Colour a field through a gradient. `stops` are (field value, colour), ascending.
    static func colorRamp(_ field: Field, stops: [(Float, NSColor)]) -> CGImage {
        precondition(!stops.isEmpty)
        let components: [(Float, [Float])] = stops.map { stop in
            let color = stop.1.usingColorSpace(.sRGB) ?? .gray
            return (stop.0, [Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent)])
        }
        var lut = [UInt8](repeating: 0, count: 256 * 3)
        for entry in 0..<256 {
            let t = Float(entry) / 255
            var lower = components[0]
            var upper = components[components.count - 1]
            for index in 0..<components.count where components[index].0 <= t { lower = components[index] }
            for index in (0..<components.count).reversed() where components[index].0 >= t { upper = components[index] }
            let span = upper.0 - lower.0
            let mix = span > 0 ? (t - lower.0) / span : 0
            for channel in 0..<3 {
                let value = lower.1[channel] + (upper.1[channel] - lower.1[channel]) * mix
                lut[entry * 3 + channel] = UInt8(max(0, min(255, value * 255)))
            }
        }
        return rgba(width: field.width, height: field.height, space: sRGB) { pixels in
            for index in 0..<(field.width * field.height) {
                let entry = Int(max(0, min(255, field.values[index] * 255)))
                pixels[index * 4] = lut[entry * 3]
                pixels[index * 4 + 1] = lut[entry * 3 + 1]
                pixels[index * 4 + 2] = lut[entry * 3 + 2]
                pixels[index * 4 + 3] = 255
            }
        }
    }

    /// Linear grayscale map (roughness, metalness, AO). Field 0...1 is remapped to `low...high`.
    static func grayscale(_ field: Field, low: Float = 0, high: Float = 1) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.linearSRGB)!
        return rgba(width: field.width, height: field.height, space: space) { pixels in
            for index in 0..<(field.width * field.height) {
                let value = low + (high - low) * max(0, min(1, field.values[index]))
                let byte = UInt8(max(0, min(255, value * 255)))
                pixels[index * 4] = byte
                pixels[index * 4 + 1] = byte
                pixels[index * 4 + 2] = byte
                pixels[index * 4 + 3] = 255
            }
        }
    }

    /// Tangent-space normal map from a height field (higher value = raised).
    static func normalMap(_ field: Field, strength: Float = 2) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.linearSRGB)!
        return rgba(width: field.width, height: field.height, space: space) { pixels in
            for y in 0..<field.height {
                for x in 0..<field.width {
                    let dx = (field[x + 1, y] - field[x - 1, y]) * strength
                    let dy = (field[x, y + 1] - field[x, y - 1]) * strength
                    let length = (dx * dx + dy * dy + 1).squareRoot()
                    let index = (y * field.width + x) * 4
                    pixels[index] = UInt8(max(0, min(255, (-dx / length * 0.5 + 0.5) * 255)))
                    pixels[index + 1] = UInt8(max(0, min(255, (dy / length * 0.5 + 0.5) * 255)))
                    pixels[index + 2] = UInt8(max(0, min(255, (1 / length * 0.5 + 0.5) * 255)))
                    pixels[index + 3] = 255
                }
            }
        }
    }

    /// Equirectangular (2:1) environment map for `scene.lightingEnvironment`:
    /// a vertical sky gradient plus soft light cards. This is what gives PBR
    /// metal and vinyl something to reflect. 8-bit, so raise
    /// `scene.lightingEnvironment.intensity` rather than expecting HDR peaks.
    static func environment(
        width: Int = 1024,
        zenith: NSColor,
        horizon: NSColor,
        ground: NSColor,
        lights: [EnvironmentLight] = []
    ) -> CGImage {
        let height = width / 2
        return draw(width: width, height: height) { context in
            let colors = [ground.cgColor, horizon.cgColor, zenith.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: sRGB, colors: colors, locations: [0, 0.5, 1])!
            context.drawLinearGradient(
                gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
            for light in lights {
                // SceneKit puts -X at the centre column of an equirectangular map,
                // +Z a quarter to its left and -Z a quarter to its right.
                var column = (0.25 - light.azimuth / 360).truncatingRemainder(dividingBy: 1)
                if column < 0 { column += 1 }
                let centerX = column * CGFloat(width)
                let centerY = (light.elevation + 90) / 180 * CGFloat(height)
                let radiusX = light.width / 360 * CGFloat(width) / 2
                let radiusY = light.height / 180 * CGFloat(height) / 2
                let clear = light.color.withAlphaComponent(0).cgColor
                let card = CGGradient(
                    colorsSpace: sRGB, colors: [light.color.cgColor, light.color.cgColor, clear] as CFArray,
                    locations: [0, 0.6, 1])!
                // Draw three times so cards that cross the seam wrap around.
                for shift in [-CGFloat(width), 0, CGFloat(width)] {
                    context.saveGState()
                    context.translateBy(x: centerX + shift, y: centerY)
                    context.scaleBy(x: max(radiusX, 1), y: max(radiusY, 1))
                    context.drawRadialGradient(
                        card, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
                    context.restoreGState()
                }
            }
        }
    }

    private static func rgba(
        width: Int, height: Int, space: CGColorSpace, _ fill: (UnsafeMutablePointer<UInt8>) -> Void
    ) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        fill(pixels)
        return context.makeImage()!
    }
}
