// After Hours: the sideboard and everything standing on or near it.
import AppKit
import SceneKit

enum AfterHoursFurniture {
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    // MARK: Sideboard

    static func sideboard() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "sideboard"
        let top = AfterHoursMaterials.sideboardTop()
        let body = AfterHoursMaterials.sideboard()
        let cz = L.boardCenterZ

        // Top slab, slightly overhanging.
        root.addChildNode(
            AfterHoursBuild.box(
                L.boardWidth, 0.045, L.boardDepth, material: top,
                at: SCNVector3(0, L.surfaceY - 0.0225, cz), chamfer: 0.004, name: "sideboardTop"))
        // Carcass.
        root.addChildNode(
            AfterHoursBuild.box(
                L.boardWidth - 0.06, 0.46, L.boardDepth - 0.05, material: body,
                at: SCNVector3(0, 0.35, cz - 0.005), chamfer: 0.003))
        // Recessed plinth.
        root.addChildNode(
            AfterHoursBuild.box(
                L.boardWidth - 0.16, 0.12, L.boardDepth - 0.14, material: AfterHoursMaterials.trim(),
                at: SCNVector3(0, 0.06, cz), chamfer: 0.002))

        // Reeded doors: four panels with dark gaps between.
        let reeds = reededMaterial()
        let doorWidth: CGFloat = (L.boardWidth - 0.10 - 3 * 0.008) / 4
        let frontZ = cz - 0.005 + (L.boardDepth - 0.05) / 2 + 0.007
        for index in 0..<4 {
            let x = -(L.boardWidth - 0.10) / 2 + doorWidth / 2 + CGFloat(index) * (doorWidth + 0.008)
            root.addChildNode(
                AfterHoursBuild.box(
                    doorWidth, 0.42, 0.014, material: reeds, at: SCNVector3(x, 0.35, frontZ), chamfer: 0.002))
        }
        // Brass pulls on the two centre doors.
        let brass = AfterHoursMaterials.brass()
        for x in [-0.075, 0.075] as [CGFloat] {
            root.addChildNode(
                AfterHoursBuild.box(0.012, 0.17, 0.014, material: brass, at: SCNVector3(x, 0.42, frontZ + 0.014), chamfer: 0.004))
        }
        // Feet-less credenza: a thin brass kick strip catches the light at the floor.
        root.addChildNode(
            AfterHoursBuild.box(L.boardWidth - 0.14, 0.006, 0.006, material: brass, at: SCNVector3(0, 0.122, cz + (L.boardDepth - 0.14) / 2 + 0.002)))
        return root
    }

    private static func reededMaterial() -> SCNMaterial {
        let size = AfterHoursMaterials.size
        let maps: [CGImage] = TextureCache.value("ah.reeds") {
            let grain = Field.wood(size: size, bands: 5, seed: 41)
            var ridge = Field(width: size, height: size)
            let count: Float = 12
            for y in 0..<size {
                for x in 0..<size {
                    let phase = Float(x) / Float(size) * count
                    let wave = 0.5 + 0.5 * cosf(phase * 2 * .pi)
                    ridge.values[y * size + x] = wave
                }
            }
            let shade = grain.combined(with: ridge) { 0.55 * $0 * 0.6 + 0.45 * $1 * 0.7 + 0.12 }
            let albedo = TextureKit.colorRamp(shade, stops: [(0, rgb(0.018, 0.010, 0.006)), (1, rgb(0.15, 0.075, 0.035))])
            let rough = TextureKit.grayscale(ridge.map { 1 - $0 * 0.5 }, low: 0.22, high: 0.5)
            let normal = TextureKit.normalMap(ridge, strength: 4.0)
            return [albedo, rough, normal]
        }
        let (albedo, rough, normal) = (maps[0], maps[1], maps[2])
        return PBR.material("ah.reeds", albedo: albedo, roughness: rough, normal: normal, normalIntensity: 1.0)
    }

    // MARK: Lamp

    /// The table lamp. Returns the node and the bulb position in world space.
    static func lamp() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "lamp"
        root.position = L.lampBase

        let base = SCNNode(
            geometry: AfterHoursLathe.geometry(
                profile: [
                    (0.0, 0.0), (0.080, 0.0), (0.088, 0.012), (0.100, 0.07), (0.098, 0.13), (0.075, 0.21),
                    (0.040, 0.265), (0.030, 0.285), (0.034, 0.30), (0.0, 0.30),
                ], segments: 48))
        base.geometry?.firstMaterial = AfterHoursMaterials.ceramic()
        root.addChildNode(base)

        let brass = AfterHoursMaterials.brass()
        let neck = SCNCylinder(radius: 0.011, height: 0.20)
        neck.firstMaterial = brass
        let neckNode = SCNNode(geometry: neck)
        neckNode.position = SCNVector3(0, 0.40, 0)
        root.addChildNode(neckNode)
        let socket = SCNCylinder(radius: 0.022, height: 0.04)
        socket.firstMaterial = brass
        let socketNode = SCNNode(geometry: socket)
        socketNode.position = SCNVector3(0, 0.50 + 0.02, 0)
        root.addChildNode(socketNode)

        // Shade, an open frustum lit from inside.
        let shadeGeometry = AfterHoursLathe.geometry(
            profile: [(0.200, 0.0), (0.110, 0.27)], segments: 56)
        shadeGeometry.firstMaterial = AfterHoursMaterials.shade()
        let shade = SCNNode(geometry: shadeGeometry)
        shade.position = SCNVector3(0, L.lampShadeBottom, 0)
        shade.castsShadow = false
        shade.name = "lampShade"
        root.addChildNode(shade)

        // The bulb: a small hot sphere so bloom has something to chew on.
        let bulb = SCNSphere(radius: 0.03)
        bulb.segmentCount = 16
        bulb.firstMaterial = AfterHoursMaterials.glow(
            "ah.bulb", color: rgb(1.0, 0.78, 0.45), intensity: 10)
        let bulbNode = SCNNode(geometry: bulb)
        bulbNode.position = SCNVector3(0, 0.63, 0)
        bulbNode.castsShadow = false
        root.addChildNode(bulbNode)
        return root
    }

    // MARK: Amplifier

    static func amplifier() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "amplifier"
        root.position = L.ampCenter
        let metal = AfterHoursMaterials.darkMetal()
        let brass = AfterHoursMaterials.brass()
        let w: CGFloat = 0.34
        let d: CGFloat = 0.24
        let h: CGFloat = 0.075
        // Chassis on four small feet.
        root.addChildNode(AfterHoursBuild.box(w, h, d, material: metal, at: SCNVector3(0, h / 2 + 0.01, 0), chamfer: 0.004))
        for x in [-w / 2 + 0.03, w / 2 - 0.03] {
            for z in [-d / 2 + 0.03, d / 2 - 0.03] {
                let foot = SCNCylinder(radius: 0.012, height: 0.01)
                foot.firstMaterial = brass
                let node = SCNNode(geometry: foot)
                node.position = SCNVector3(x, 0.005, z)
                root.addChildNode(node)
            }
        }
        // Brass fascia, knobs and indicators.
        root.addChildNode(AfterHoursBuild.box(w - 0.02, h - 0.016, 0.004, material: brass, at: SCNVector3(0, h / 2 + 0.01, d / 2 + 0.002)))
        let knob = AfterHoursLathe.geometry(
            profile: [(0, 0.0), (0.016, 0.0), (0.017, 0.006), (0.014, 0.022), (0.0, 0.024)], segments: 24)
        knob.firstMaterial = metal
        for x in [-0.095, 0.0, 0.095] as [CGFloat] {
            let node = SCNNode(geometry: knob)
            node.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            node.position = SCNVector3(x, h / 2 + 0.01, d / 2 + 0.004)
            root.addChildNode(node)
        }
        let colors: [NSColor] = [rgb(1.0, 0.55, 0.12), rgb(0.35, 1.0, 0.45), rgb(1.0, 0.30, 0.16)]
        for (index, color) in colors.enumerated() {
            let dot = SCNSphere(radius: 0.0048)
            dot.segmentCount = 10
            dot.firstMaterial = AfterHoursMaterials.glow("ah.indicator\(index)", color: color, intensity: 5)
            let node = SCNNode(geometry: dot)
            node.position = SCNVector3(-0.13 + CGFloat(index) * 0.026, h + 0.010 - 0.012, d / 2 + 0.006)
            node.castsShadow = false
            root.addChildNode(node)
        }
        // Valves along the back of the top: glass envelope with a glowing filament.
        let envelope = AfterHoursLathe.geometry(
            profile: [(0, 0.0), (0.016, 0.0), (0.018, 0.02), (0.019, 0.06), (0.016, 0.082), (0.008, 0.094), (0, 0.098)],
            segments: 20)
        envelope.firstMaterial = AfterHoursMaterials.glass(
            "ah.valveGlass", tint: rgb(1.0, 0.7, 0.4), opacity: 0.30)
        let filament = SCNCylinder(radius: 0.005, height: 0.06)
        filament.firstMaterial = AfterHoursMaterials.glow("ah.filament", color: rgb(1.0, 0.45, 0.10), intensity: 7)
        for (index, x) in ([-0.105, -0.035, 0.035, 0.105] as [CGFloat]).enumerated() {
            let tube = SCNNode(geometry: envelope)
            tube.position = SCNVector3(x, h + 0.01, -0.045 + (index % 2 == 0 ? 0 : 0.0))
            tube.castsShadow = false
            root.addChildNode(tube)
            let core = SCNNode(geometry: filament)
            core.position = SCNVector3(0, 0.04, 0)
            core.castsShadow = false
            tube.addChildNode(core)
        }
        return root
    }

    // MARK: Decanter and glass

    static func decanterAndGlass() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "decanter"
        let glassMaterial = AfterHoursMaterials.glass("ah.decanterGlass", tint: rgb(0.8, 0.9, 0.95), opacity: 0.22)
        let decanter = SCNNode(
            geometry: AfterHoursLathe.geometry(
                profile: [
                    (0, 0.0), (0.050, 0.0), (0.060, 0.012), (0.062, 0.05), (0.052, 0.11), (0.026, 0.15),
                    (0.015, 0.18), (0.016, 0.24), (0.022, 0.255), (0.016, 0.256),
                ], segments: 36))
        decanter.geometry?.firstMaterial = glassMaterial
        decanter.position = L.decanterBase
        decanter.castsShadow = false
        root.addChildNode(decanter)
        let liquid = SCNNode(
            geometry: AfterHoursLathe.geometry(
                profile: [(0, 0.004), (0.046, 0.004), (0.056, 0.014), (0.058, 0.05), (0.048, 0.105), (0.0, 0.112)],
                segments: 32))
        liquid.geometry?.firstMaterial = AfterHoursMaterials.liquid()
        liquid.position = L.decanterBase
        liquid.castsShadow = false
        root.addChildNode(liquid)

        let tumbler = SCNNode(
            geometry: AfterHoursLathe.geometry(
                profile: [(0, 0.0), (0.028, 0.0), (0.032, 0.006), (0.036, 0.09), (0.0, 0.09)], segments: 32))
        tumbler.geometry?.firstMaterial = glassMaterial
        tumbler.position = L.glassBase
        tumbler.castsShadow = false
        root.addChildNode(tumbler)
        let drink = SCNNode(
            geometry: AfterHoursLathe.geometry(
                profile: [(0, 0.008), (0.026, 0.008), (0.030, 0.012), (0.032, 0.040), (0.0, 0.040)], segments: 28))
        drink.geometry?.firstMaterial = AfterHoursMaterials.liquid()
        drink.position = L.glassBase
        drink.castsShadow = false
        root.addChildNode(drink)
        return root
    }

    // MARK: Picture and records

    static func picture() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "picture"
        root.position = L.pictureCenter
        let w: CGFloat = 0.50
        let h: CGFloat = 0.64
        let border: CGFloat = 0.03
        let brass = AfterHoursMaterials.brass("ah.frame")
        root.addChildNode(AfterHoursBuild.box(w, border, 0.03, material: brass, at: SCNVector3(0, h / 2 - border / 2, 0.015)))
        root.addChildNode(AfterHoursBuild.box(w, border, 0.03, material: brass, at: SCNVector3(0, -h / 2 + border / 2, 0.015)))
        root.addChildNode(AfterHoursBuild.box(border, h - 2 * border, 0.03, material: brass, at: SCNVector3(-w / 2 + border / 2, 0, 0.015)))
        root.addChildNode(AfterHoursBuild.box(border, h - 2 * border, 0.03, material: brass, at: SCNVector3(w / 2 - border / 2, 0, 0.015)))
        let canvas = SCNPlane(width: w - 2 * border, height: h - 2 * border)
        canvas.firstMaterial = AfterHoursMaterials.canvas(size: CGSize(width: 256, height: 330))
        let canvasNode = SCNNode(geometry: canvas)
        canvasNode.position = SCNVector3(0, 0, 0.008)
        root.addChildNode(canvasNode)
        let glass = SCNPlane(width: w - 2 * border, height: h - 2 * border)
        glass.firstMaterial = AfterHoursMaterials.glass("ah.pictureGlass", tint: rgb(0.9, 0.95, 1.0), opacity: 0.10)
        let glassNode = SCNNode(geometry: glass)
        glassNode.position = SCNVector3(0, 0, 0.022)
        glassNode.castsShadow = false
        root.addChildNode(glassNode)
        return root
    }

    /// A short row of record spines on the floor, the last few leaning on the wall.
    static func records() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "records"
        root.position = L.recordsBase
        let palette: [NSColor] = [
            rgb(0.34, 0.07, 0.06), rgb(0.07, 0.20, 0.22), rgb(0.42, 0.30, 0.12), rgb(0.12, 0.12, 0.15),
            rgb(0.45, 0.20, 0.10), rgb(0.10, 0.25, 0.14), rgb(0.36, 0.34, 0.30), rgb(0.22, 0.10, 0.28),
        ]
        let materials = palette.map { AfterHoursMaterials.record(spine: $0) }
        var random = SeededRandom(seed: 5150)
        var x: CGFloat = 0
        let leanAngle: CGFloat = 0.17
        for index in 0..<22 {
            let thickness = CGFloat(0.0035 + random.unit() * 0.003)
            let height = 0.312 + CGFloat(random.unit()) * 0.004
            let box = SCNBox(width: thickness, height: height, length: 0.312, chamferRadius: 0.0004)
            box.firstMaterial = materials[Int(random.unit() * Float(materials.count)) % materials.count]
            let node = SCNNode(geometry: box)
            let leaning = index >= 17
            // The first leaning record starts one lean-width away, so its top rests on the last upright one.
            if index == 17 { x += sin(leanAngle) * 0.312 }
            let lean: CGFloat = leaning ? leanAngle : 0
            node.eulerAngles = SCNVector3(0, 0, lean)
            node.position = SCNVector3(x - sin(lean) * height / 2, cos(lean) * height / 2, 0)
            root.addChildNode(node)
            x += (thickness + 0.0008) / max(cos(lean), 0.5)
        }
        return root
    }
}
