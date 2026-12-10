// PACKAGE: listening-room. Small things that make the room lived in: plant, prints, vase, mug, books, curtains.
import AppKit
import SceneKit

enum ListeningRoomDecor {
    // MARK: Plant

    /// Fiddle-leaf style plant in a ceramic pot. Pot centre is the node origin, on the floor.
    static func buildPlant(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "plant"
        let glaze = m.material("lr.pot", m.glaze, tiling: (1, 1), normal: 0.6)
        let potProfile: [(r: Double, y: Double)] = [
            (0.0, 0.0), (0.11, 0.0), (0.135, 0.012), (0.17, 0.12), (0.2, 0.26), (0.205, 0.33), (0.215, 0.345),
            (0.205, 0.352), (0.19, 0.345),
        ]
        let pot = SCNNode(geometry: ListeningRoomGeometry.lathe(profile: potProfile, segments: 48))
        pot.geometry?.firstMaterial = glaze
        pot.name = "pot"
        root.addChildNode(pot)
        let soil = SCNCylinder(radius: 0.19, height: 0.01)
        soil.firstMaterial = PBR.material("lr.soil", albedo: NSColor(srgbRed: 0.12, green: 0.08, blue: 0.05, alpha: 1), roughness: 0.95)
        let soilNode = SCNNode(geometry: soil)
        soilNode.position = SCNVector3(0, 0.325, 0)
        root.addChildNode(soilNode)

        // Foliage: three curved trunks with alternating leaves.
        var leaves = ListeningRoomMesh()
        var stems = ListeningRoomMesh()
        var random = SeededRandom(seed: 1234)
        let trunks: [(lean: SIMD2<Double>, height: Double, count: Int)] = [
            (SIMD2(-0.05, 0.02), 1.30, 13), (SIMD2(0.12, -0.04), 1.05, 11), (SIMD2(0.02, 0.1), 0.78, 8),
        ]
        for (index, trunk) in trunks.enumerated() {
            let base = SIMD3<Double>(Double(index - 1) * 0.045, 0.33, Double(index % 2) * 0.05 - 0.02)
            func point(_ s: Double) -> SIMD3<Double> {
                SIMD3(
                    base.x + trunk.lean.x * s * s * trunk.height, base.y + trunk.height * s,
                    base.z + trunk.lean.y * s * s * trunk.height)
            }
            var path: [SIMD3<Double>] = []
            for step in 0...10 { path.append(point(Double(step) / 10)) }
            addTube(to: &stems, path: path, radius: 0.011, taper: 0.55)
            for leaf in 0..<trunk.count {
                let s = 0.30 + 0.70 * Double(leaf) / Double(trunk.count - 1)
                let yaw = Double(leaf) * 2.399963 + Double(index) * 1.1
                let size = (1.0 - 0.28 * s) * (0.85 + 0.3 * Double(random.unit()))
                let pitch = 0.55 + 0.5 * Double(random.unit()) - 0.25 * s
                let rect = CGRect(x: 0, y: 0, width: 1, height: 1)
                ListeningRoomGeometry.addLeaf(
                    to: &leaves, origin: point(s), yaw: yaw, pitch: pitch, length: 0.34 * size, width: 0.21 * size,
                    droop: 0.22 + 0.15 * Double(random.unit()), fold: 0.18, uvRect: rect)
            }
            // Crown leaf at the top, pointing up and out.
            ListeningRoomGeometry.addLeaf(
                to: &leaves, origin: point(1), yaw: Double(index) * 2.1, pitch: 1.1, length: 0.28, width: 0.17, droop: 0.1,
                fold: 0.2, uvRect: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let leafMaterial = m.material("lr.leaf", m.leaf, normal: 1.0)
        leafMaterial.isDoubleSided = true
        let leafNode = SCNNode(geometry: leaves.geometry)
        leafNode.geometry?.firstMaterial = leafMaterial
        leafNode.name = "leaves"
        root.addChildNode(leafNode)
        let stemMaterial = PBR.material(
            "lr.stem", albedo: NSColor(srgbRed: 0.30, green: 0.26, blue: 0.14, alpha: 1), roughness: 0.7)
        let stemNode = SCNNode(geometry: stems.geometry)
        stemNode.geometry?.firstMaterial = stemMaterial
        stemNode.name = "stems"
        root.addChildNode(stemNode)
        return root
    }

    static func addTube(to mesh: inout ListeningRoomMesh, path: [SIMD3<Double>], radius: Double, taper: Double, sides: Int = 8) {
        guard path.count > 1 else { return }
        let base = Int32(mesh.positions.count)
        for (index, point) in path.enumerated() {
            let a = path[max(0, index - 1)]
            let b = path[min(path.count - 1, index + 1)]
            let tangent = simd_normalize(b - a)
            let reference = Swift.abs(tangent.y) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
            let n1 = simd_normalize(simd_cross(tangent, reference))
            let n2 = simd_cross(tangent, n1)
            let t = Double(index) / Double(path.count - 1)
            let r = radius * (1 - (1 - taper) * t)
            for side in 0...sides {
                let angle = Double(side) / Double(sides) * 2 * Double.pi
                let dir = n1 * cos(angle) + n2 * sin(angle)
                let p = point + dir * r
                mesh.positions.append(SCNVector3(p.x, p.y, p.z))
                mesh.normals.append(SCNVector3(dir.x, dir.y, dir.z))
                mesh.uvs.append(CGPoint(x: Double(side) / Double(sides), y: t))
            }
        }
        let stride = Int32(sides + 1)
        for row in 0..<(path.count - 1) {
            for side in 0..<sides {
                let a = base + Int32(row) * stride + Int32(side)
                let b = a + 1
                let c = a + stride
                let d = c + 1
                mesh.indices += [a, b, c, b, d, c]
            }
        }
    }

    // MARK: Prints

    /// Framed prints above the console. Returns one node holding all three.
    static func buildPrints(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "prints"
        let frameWood = PBR.material(
            "lr.frame", albedo: NSColor(srgbRed: 0.62, green: 0.44, blue: 0.27, alpha: 1), roughness: 0.45,
            normal: m.teak.normal, normalIntensity: 0.5)
        let layout: [(index: Int, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat)] = [
            (0, -0.12, 1.66, 0.60, 0.80), (1, 0.50, 1.74, 0.50, 0.50), (2, 0.50, 1.30, 0.30, 0.375),
        ]
        for item in layout {
            let node = framedPrint(m, image: m.prints[item.index], width: item.w, height: item.h, frame: frameWood)
            node.position = SCNVector3(item.x, item.y, ListeningRoomLayout.wallFrontZ + 0.016)
            root.addChildNode(node)
        }
        return root
    }

    private static func framedPrint(
        _ m: ListeningRoomMaterials, image: CGImage, width: CGFloat, height: CGFloat, frame: SCNMaterial
    ) -> SCNNode {
        let root = SCNNode()
        let bar: CGFloat = 0.022
        let depth: CGFloat = 0.032
        func t(_ n: String, _ size: SCNVector3, _ mat: SCNMaterial, _ at: SCNVector3, _ chamfer: CGFloat) -> SCNNode {
            ListeningRoomFurniture.box(n, size, mat, at: at, chamfer: chamfer)
        }
        root.addChildNode(t("top", SCNVector3(width, bar, depth), frame, SCNVector3(0, height / 2 - bar / 2, 0), 0.002))
        root.addChildNode(t("bottom", SCNVector3(width, bar, depth), frame, SCNVector3(0, -height / 2 + bar / 2, 0), 0.002))
        root.addChildNode(t("left", SCNVector3(bar, height - 2 * bar, depth), frame, SCNVector3(-width / 2 + bar / 2, 0, 0), 0.002))
        root.addChildNode(t("right", SCNVector3(bar, height - 2 * bar, depth), frame, SCNVector3(width / 2 - bar / 2, 0, 0), 0.002))
        let matMaterial = m.paint("lr.mat", color: NSColor(srgbRed: 0.96, green: 0.94, blue: 0.89, alpha: 1), roughness: 0.8)
        let matPlane = SCNPlane(width: width - 2 * bar, height: height - 2 * bar)
        matPlane.firstMaterial = matMaterial
        let matNode = SCNNode(geometry: matPlane)
        matNode.position = SCNVector3(0, 0, -depth / 2 + 0.006)
        root.addChildNode(matNode)
        let margin: CGFloat = 0.06
        let art = SCNPlane(width: width - 2 * bar - 2 * margin, height: height - 2 * bar - 2 * margin)
        art.firstMaterial = PBR.material("lr.print", albedo: image, roughness: 0.75)
        let artNode = SCNNode(geometry: art)
        artNode.position = SCNVector3(0, 0, -depth / 2 + 0.0075)
        root.addChildNode(artNode)
        return root
    }

    // MARK: Console things

    static func buildVase(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "vase"
        let profile: [(r: Double, y: Double)] = [
            (0, 0), (0.045, 0), (0.06, 0.03), (0.075, 0.09), (0.07, 0.16), (0.04, 0.22), (0.026, 0.27), (0.03, 0.30),
            (0.034, 0.305), (0.026, 0.30),
        ]
        let vase = SCNNode(geometry: ListeningRoomGeometry.lathe(profile: profile, segments: 40))
        let glaze = PBR.material(
            "lr.vase", albedo: NSColor(srgbRed: 0.90, green: 0.86, blue: 0.76, alpha: 1), roughness: 0.2,
            normal: m.glaze.normal, normalIntensity: 0.3)
        vase.geometry?.firstMaterial = glaze
        root.addChildNode(vase)
        // Dried grasses.
        var mesh = ListeningRoomMesh()
        var heads = ListeningRoomMesh()
        var random = SeededRandom(seed: 4242)
        for index in 0..<9 {
            let angle = Double(index) * 2.4
            let lean = 0.07 + 0.12 * Double(random.unit())
            let height = 0.42 + 0.22 * Double(random.unit())
            var path: [SIMD3<Double>] = []
            for step in 0...6 {
                let t = Double(step) / 6
                path.append(SIMD3(cos(angle) * lean * t * t, 0.28 + height * t, sin(angle) * lean * t * t))
            }
            addTube(to: &mesh, path: path, radius: 0.0025, taper: 0.7, sides: 5)
            let top = path.last!
            heads.addGrid(columns: 6, rows: 4, flip: false) { s, t in
                let a = s * 2 * Double.pi
                let radius = 0.011 * sin(Double.pi * t) + 0.0005
                return top + SIMD3(cos(a) * radius, t * 0.07, sin(a) * radius)
            }
        }
        let tan = PBR.material("lr.grass", albedo: NSColor(srgbRed: 0.76, green: 0.64, blue: 0.40, alpha: 1), roughness: 0.8)
        let grass = SCNNode(geometry: mesh.geometry)
        grass.geometry?.firstMaterial = tan
        root.addChildNode(grass)
        let headNode = SCNNode(geometry: heads.geometry)
        headNode.geometry?.firstMaterial = tan
        root.addChildNode(headNode)
        return root
    }

    static func buildMugAndBooks(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "books and mug"
        let colors: [(NSColor, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (NSColor(srgbRed: 0.22, green: 0.33, blue: 0.40, alpha: 1), 0.24, 0.035, 0.18, 0.05),
            (NSColor(srgbRed: 0.78, green: 0.42, blue: 0.27, alpha: 1), 0.22, 0.028, 0.16, -0.12),
            (NSColor(srgbRed: 0.90, green: 0.84, blue: 0.68, alpha: 1), 0.20, 0.024, 0.15, 0.08),
        ]
        var y: CGFloat = 0
        for (index, book) in colors.enumerated() {
            let cover = PBR.material("lr.book\(index)", albedo: book.0, roughness: 0.65, normal: m.fabric.normal, normalIntensity: 0.6)
            let node = ListeningRoomFurniture.box(
                "book\(index)", SCNVector3(book.1, book.2, book.3), cover, at: SCNVector3(0, y + book.2 / 2, 0), chamfer: 0.002)
            node.eulerAngles = SCNVector3(0, book.4, 0)
            root.addChildNode(node)
            y += book.2
        }
        // Mug on top.
        let profile: [(r: Double, y: Double)] = [
            (0, 0), (0.030, 0), (0.038, 0.004), (0.040, 0.05), (0.042, 0.088), (0.040, 0.09), (0.036, 0.088),
            (0.036, 0.008), (0.0, 0.008),
        ]
        let mug = SCNNode(geometry: ListeningRoomGeometry.lathe(profile: profile, segments: 40))
        mug.geometry?.firstMaterial = PBR.material(
            "lr.mug", albedo: NSColor(srgbRed: 0.28, green: 0.40, blue: 0.40, alpha: 1), roughness: 0.22, normal: m.glaze.normal,
            normalIntensity: 0.2)
        mug.position = SCNVector3(0.0, y, 0.0)
        root.addChildNode(mug)
        let handle = SCNTorus(ringRadius: 0.025, pipeRadius: 0.006)
        handle.firstMaterial = mug.geometry?.firstMaterial
        let handleNode = SCNNode(geometry: handle)
        handleNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        handleNode.position = SCNVector3(0.055, y + 0.048, 0)
        handleNode.scale = SCNVector3(1, 1, 1.2)
        root.addChildNode(handleNode)
        return root
    }

    // MARK: Curtains

    static func buildCurtains(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "curtains"
        let sheer = m.material("lr.sheer", m.fabric, tiling: (3, 5), normal: 0.5)
        sheer.isDoubleSided = true
        sheer.transparency = 0.48
        sheer.transparencyMode = .dualLayer
        sheer.writesToDepthBuffer = false
        sheer.emission.contents = m.fabric.albedo
        sheer.emission.intensity = 0.8
        let top: CGFloat = 2.30
                let z = ListeningRoomLayout.wallFrontZ + 0.11
        for (name, x, drop) in [("left sheer", CGFloat(-2.18), CGFloat(2.2)), ("right sheer", CGFloat(-0.86), CGFloat(1.38))] {
            let geometry = ListeningRoomGeometry.curtain(
                width: 0.46, height: Double(drop), pleats: 5, depth: 0.028, gather: 1.0)
            geometry.firstMaterial = sheer
            let node = SCNNode(geometry: geometry)
            node.name = name
            node.position = SCNVector3(x, top, z)
            node.castsShadow = false
            root.addChildNode(node)
        }
        // Rod and finials.
        let brass = m.brass()
        let rod = SCNCylinder(radius: 0.011, height: 1.96)
        rod.firstMaterial = brass
        let rodNode = SCNNode(geometry: rod)
        rodNode.eulerAngles = SCNVector3(0, 0, CGFloat.pi / 2)
        rodNode.position = SCNVector3(-1.52, top + 0.02, z)
        root.addChildNode(rodNode)
        for x in [CGFloat(-2.5), CGFloat(-0.54)] {
            let finial = SCNSphere(radius: 0.022)
            finial.firstMaterial = brass
            let node = SCNNode(geometry: finial)
            node.position = SCNVector3(x, top + 0.02, z)
            root.addChildNode(node)
        }
        return root
    }
}
