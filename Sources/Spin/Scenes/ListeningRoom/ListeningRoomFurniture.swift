// PACKAGE: listening-room. Shell of the room and its larger furniture. All metres, +Y up, +Z to the viewer.
import AppKit
import SceneKit

/// Fixed layout numbers shared by the builders, the lights and the camera framings.
enum ListeningRoomLayout {
    static let wallFrontZ: CGFloat = -0.31
    static let wallThickness: CGFloat = 0.15
    static let wallHeight: CGFloat = 2.7

    /// Window opening in the back wall.
    static let windowX: ClosedRange<CGFloat> = -2.0 ... -1.0
    static let windowY: ClosedRange<CGFloat> = 0.85 ... 2.15

    /// Console (sideboard): top surface, size and centre.
    static let consoleTopY: CGFloat = 0.62
    static let consoleWidth: CGFloat = 2.0
    static let consoleDepth: CGFloat = 0.52
    static let consoleCenterZ: CGFloat = -0.04

    /// Where the rig node sits (origin on the console top, under the plinth centre).
    static let rigPosition = SCNVector3(0, consoleTopY, consoleCenterZ)
    /// Rig points in world space.
    static var recordWorld: SCNVector3 {
        SCNVector3(
            rigPosition.x + RigMetrics.recordCenter.x, rigPosition.y + RigMetrics.recordCenter.y,
            rigPosition.z + RigMetrics.recordCenter.z)
    }
}

enum ListeningRoomFurniture {
    // MARK: Helpers

    static func box(
        _ name: String, _ size: SCNVector3, _ material: SCNMaterial, at position: SCNVector3,
        chamfer: CGFloat = 0
    ) -> SCNNode {
        let geometry = SCNBox(width: size.x, height: size.y, length: size.z, chamferRadius: chamfer)
        geometry.chamferSegmentCount = chamfer > 0 ? 2 : 1
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.name = name
        node.position = position
        return node
    }

    /// A box whose material tiling follows its size (`metresPerTile` of surface per texture repeat).
    static func tiledBox(
        _ name: String, _ size: SCNVector3, base: SCNMaterial, metresPerTile: CGFloat, at position: SCNVector3,
        chamfer: CGFloat = 0, grainAlongX: Bool = true
    ) -> SCNNode {
        let material = base.copy() as! SCNMaterial
        // The faces of an SCNBox each map the texture once, so use the two largest extents.
        let dims = [size.x, size.y, size.z].sorted()
        let u = Float(dims[2] / metresPerTile)
        let v = Float(dims[1] / metresPerTile)
        let transform = SCNMatrix4MakeScale(CGFloat(max(0.1, u)), CGFloat(max(0.1, v)), 1)
        for property in [material.diffuse, material.roughness, material.normal] { property.contentsTransform = transform }
        return box(name, size, material, at: position, chamfer: chamfer)
    }

    // MARK: Room shell

    static func buildWall(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "wall"
        let z = ListeningRoomLayout.wallFrontZ - ListeningRoomLayout.wallThickness / 2
        let t = ListeningRoomLayout.wallThickness
        let h = ListeningRoomLayout.wallHeight
        let wx = ListeningRoomLayout.windowX
        let wy = ListeningRoomLayout.windowY
        let base = m.material("lr.plaster", m.plaster, tiling: (1, 1), normal: 0.35)
        // (x range, y range)
        let pieces: [(ClosedRange<CGFloat>, ClosedRange<CGFloat>)] = [
            (-3.8 ... wx.lowerBound, 0 ... h), (wx.upperBound ... 3.8, 0 ... h),
            (wx, 0 ... wy.lowerBound), (wx, wy.upperBound ... h),
        ]
        for (index, piece) in pieces.enumerated() {
            let width = piece.0.upperBound - piece.0.lowerBound
            let height = piece.1.upperBound - piece.1.lowerBound
            let node = tiledBox(
                "wall\(index)", SCNVector3(width, height, t), base: base, metresPerTile: 1.6,
                at: SCNVector3((piece.0.lowerBound + piece.0.upperBound) / 2, (piece.1.lowerBound + piece.1.upperBound) / 2, z))
            root.addChildNode(node)
        }
        // Side walls close the room (they also stop sunlight sneaking around the ends of the back wall).
        for (name, x) in [("wall left", CGFloat(-3.85)), ("wall right", CGFloat(3.85))] {
            let side = tiledBox(
                name, SCNVector3(0.1, h, 6.5), base: base, metresPerTile: 1.6,
                at: SCNVector3(x, h / 2, ListeningRoomLayout.wallFrontZ - t + 3.25))
            root.addChildNode(side)
        }
        return root
    }

    static func buildFloor(_ m: ListeningRoomMaterials) -> SCNNode {
        let plane = SCNPlane(width: 7.6, height: 6)
        let material = m.material("lr.floor", m.oak, tiling: (7.6 / 2.24, 6 / 2.24), normal: 1.0)
        plane.firstMaterial = material
        let node = SCNNode(geometry: plane)
        node.name = "floor"
        node.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        node.position = SCNVector3(0, 0, 2.55)
        return node
    }

    static func buildSkirting(_ m: ListeningRoomMaterials) -> SCNNode {
        let material = m.paint("lr.skirting", color: NSColor(srgbRed: 0.93, green: 0.90, blue: 0.84, alpha: 1), roughness: 0.42)
        let z = ListeningRoomLayout.wallFrontZ + 0.011
        let node = SCNNode()
        node.name = "skirting"
        // The window opening starts above the skirting, so one board spans the whole wall.
        node.addChildNode(box("skirt", SCNVector3(7.6, 0.11, 0.022), material, at: SCNVector3(0, 0.055, z), chamfer: 0.004))
        node.addChildNode(box("skirt cap", SCNVector3(7.6, 0.014, 0.03), material, at: SCNVector3(0, 0.116, z + 0.003), chamfer: 0.004))
        return node
    }

    // MARK: Window

    static func buildWindow(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "window"
        let paint = m.paint("lr.window.paint", color: NSColor(srgbRed: 0.94, green: 0.92, blue: 0.87, alpha: 1), roughness: 0.4)
        let wx = ListeningRoomLayout.windowX
        let wy = ListeningRoomLayout.windowY
        let cx = (wx.lowerBound + wx.upperBound) / 2
        let cy = (wy.lowerBound + wy.upperBound) / 2
        let width = wx.upperBound - wx.lowerBound
        let height = wy.upperBound - wy.lowerBound
        let z = ListeningRoomLayout.wallFrontZ - 0.075
        let depth: CGFloat = 0.07
        let bar: CGFloat = 0.065
        let slim: CGFloat = 0.04
        // Outer frame.
        root.addChildNode(box("frame top", SCNVector3(width, bar, depth), paint, at: SCNVector3(cx, wy.upperBound - bar / 2, z), chamfer: 0.003))
        root.addChildNode(box("frame bottom", SCNVector3(width, bar, depth), paint, at: SCNVector3(cx, wy.lowerBound + bar / 2, z), chamfer: 0.003))
        root.addChildNode(box("frame left", SCNVector3(bar, height, depth), paint, at: SCNVector3(wx.lowerBound + bar / 2, cy, z), chamfer: 0.003))
        root.addChildNode(box("frame right", SCNVector3(bar, height, depth), paint, at: SCNVector3(wx.upperBound - bar / 2, cy, z), chamfer: 0.003))
        // Mullion: one vertical, two horizontal bars (six panes).
        root.addChildNode(box("mullion v", SCNVector3(slim, height - 2 * bar, depth * 0.8), paint, at: SCNVector3(cx, cy, z), chamfer: 0.002))
        for index in 1...2 {
            let y = wy.lowerBound + bar + (height - 2 * bar) * CGFloat(index) / 3
            root.addChildNode(box("mullion h\(index)", SCNVector3(width - 2 * bar, slim, depth * 0.8), paint, at: SCNVector3(cx, y, z), chamfer: 0.002))
        }
        // Sill that sticks out into the room.
        root.addChildNode(
            box("sill", SCNVector3(width + 0.16, 0.035, 0.24), paint,
                at: SCNVector3(cx, wy.lowerBound - 0.0175 + 0.002, ListeningRoomLayout.wallFrontZ + 0.04), chamfer: 0.006))

        // Bright sky seen through the opening: emissive, never lit, never casts a shadow.
        let sky = SCNPlane(width: 7, height: 4.5)
        let skyMaterial = PBR.material(
            "lr.sky", albedo: NSColor.black, roughness: 1, emission: m.sky)
        skyMaterial.emission.intensity = 2.0
        sky.firstMaterial = skyMaterial
        let skyNode = SCNNode(geometry: sky)
        skyNode.name = "sky"
        skyNode.castsShadow = false
        skyNode.position = SCNVector3(cx, cy, -2.6)
        root.addChildNode(skyNode)
        return root
    }

    // MARK: Console

    /// Returns the console node and writes nothing else; the rig sits at `ListeningRoomLayout.rigPosition`.
    static func buildConsole(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "console"
        let teak = m.material("lr.teak", m.teak, tiling: (1, 1), normal: 1.0)
        let topY = ListeningRoomLayout.consoleTopY
        let width = ListeningRoomLayout.consoleWidth
        let depth = ListeningRoomLayout.consoleDepth
        let cz = ListeningRoomLayout.consoleCenterZ

        // Top slab.
        root.addChildNode(
            tiledBox("console top", SCNVector3(width, 0.04, depth), base: teak, metresPerTile: 1.0,
                at: SCNVector3(0, topY - 0.02, cz), chamfer: 0.006))

        // Carcass (open cubby on the right, doors on the left).
        let carcassBottom: CGFloat = 0.25
        let carcassTop = topY - 0.04
        let carcassHeight = carcassTop - carcassBottom
        let carcassCenterY = (carcassTop + carcassBottom) / 2
        let bodyWidth = width - 0.06
        let bodyDepth = depth - 0.06
        let bodyZ = cz - 0.0
        let panel: CGFloat = 0.022
        let darkWood = teak.copy() as! SCNMaterial
        darkWood.diffuse.contents = NSColor(srgbRed: 0.5, green: 0.32, blue: 0.2, alpha: 1)
        darkWood.multiply.contents = NSColor(white: 0.55, alpha: 1)
        let sideNames = [("left end", -bodyWidth / 2 + panel / 2), ("right end", bodyWidth / 2 - panel / 2)]
        for (name, x) in sideNames {
            root.addChildNode(
                tiledBox(name, SCNVector3(panel, carcassHeight, bodyDepth), base: teak, metresPerTile: 1.0,
                    at: SCNVector3(x, carcassCenterY, bodyZ)))
        }
        root.addChildNode(
            tiledBox("bottom", SCNVector3(bodyWidth, panel, bodyDepth), base: teak, metresPerTile: 1.0,
                at: SCNVector3(0, carcassBottom + panel / 2, bodyZ)))
        root.addChildNode(
            tiledBox("back", SCNVector3(bodyWidth, carcassHeight, 0.012), base: darkWood, metresPerTile: 1.0,
                at: SCNVector3(0, carcassCenterY, bodyZ - bodyDepth / 2 + 0.006)))
        let dividerX: CGFloat = 0.30
        root.addChildNode(
            tiledBox("divider", SCNVector3(panel, carcassHeight, bodyDepth), base: teak, metresPerTile: 1.0,
                at: SCNVector3(dividerX, carcassCenterY, bodyZ)))

        // Doors, with a small gap between them and a brass pull each.
        let doorsLeft = -bodyWidth / 2 + panel
        let doorsRight = dividerX - panel / 2
        let doorGap: CGFloat = 0.006
        let doorWidth = (doorsRight - doorsLeft - 3 * doorGap) / 2
        let doorHeight = carcassHeight - panel - 0.012
        let doorZ = bodyZ + bodyDepth / 2 + 0.008
        let brass = m.brass()
        for index in 0..<2 {
            let x = doorsLeft + doorGap + doorWidth / 2 + CGFloat(index) * (doorWidth + doorGap)
            let y = carcassBottom + panel + 0.006 + doorHeight / 2
            let door = tiledBox(
                "door\(index)", SCNVector3(doorWidth, doorHeight, 0.02), base: teak, metresPerTile: 0.9,
                at: SCNVector3(x, y, doorZ), chamfer: 0.002)
            root.addChildNode(door)
            // A recessed-looking inset: slightly darker panel.
            let inset = tiledBox(
                "door inset\(index)", SCNVector3(doorWidth - 0.1, doorHeight - 0.1, 0.004), base: darkWood, metresPerTile: 0.9,
                at: SCNVector3(x, y, doorZ + 0.011))
            inset.name = "inset\(index)"
            root.addChildNode(inset)
            let pull = SCNCylinder(radius: 0.006, height: 0.11)
            pull.firstMaterial = brass
            let pullNode = SCNNode(geometry: pull)
            let side: CGFloat = index == 0 ? 1 : -1
            pullNode.position = SCNVector3(x + side * (doorWidth / 2 - 0.035), y, doorZ + 0.03)
            root.addChildNode(pullNode)
        }

        // Open cubby on the right: record spines.
        let spineMaterial = PBR.material(
            "lr.spines", albedo: m.spines, roughness: 0.62)
        var mesh = ListeningRoomMesh()
        var random = SeededRandom(seed: 909)
        var x = dividerX + panel / 2 + 0.014
        let limit = bodyWidth / 2 - panel - 0.01
        let spineHeight = carcassHeight - panel - 0.03
        while x < limit - 0.02 {
            let thickness = Double(0.011 + 0.010 * random.unit())
            let tall = Double(spineHeight) - Double(random.unit()) * 0.025
            let column = Int(random.unit() * 8) % 8
            let rect = CGRect(x: CGFloat(column) / 8 + 0.004, y: 0.04, width: 1.0 / 8 - 0.008, height: 0.92)
            let cx = Double(x) + thickness / 2
            mesh.addBox(
                center: SIMD3<Double>(cx, Double(carcassBottom + panel) + tall / 2 + 0.002, Double(bodyZ) + 0.01),
                size: SIMD3<Double>(thickness, tall, Double(bodyDepth) - 0.08), uvRect: rect)
            x += CGFloat(thickness) + 0.0012
        }
        let spineNode = SCNNode(geometry: mesh.geometry)
        spineNode.geometry?.firstMaterial = spineMaterial
        spineNode.name = "record spines"
        root.addChildNode(spineNode)

        // Legs: four tapered, splayed.
        let legMaterial = teak
        for (sx, sz) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
            let leg = SCNCone(topRadius: 0.026, bottomRadius: 0.014, height: 0.27)
            leg.radialSegmentCount = 20
            leg.firstMaterial = legMaterial
            let node = SCNNode(geometry: leg)
            node.name = "leg"
            node.position = SCNVector3(CGFloat(sx) * (width / 2 - 0.12), 0.135, cz + CGFloat(sz) * (depth / 2 - 0.1))
            // Splay the foot outwards (rotation about Z moves +Y toward -X for positive angles).
            node.eulerAngles = SCNVector3(-CGFloat(sz) * 0.07, 0, CGFloat(sx) * 0.1)
            root.addChildNode(node)
        }
        return root
    }

    // MARK: Speakers

    static func buildSpeaker(_ m: ListeningRoomMaterials, at x: CGFloat, yaw: CGFloat) -> SCNNode {
        let root = SCNNode()
        root.name = "speaker"
        let teak = m.material("lr.speaker.wood", m.teak, normal: 1.0)
        let cloth = m.material("lr.speaker.cloth", m.fabric, tiling: (2, 4), normal: 1.0)
        let width: CGFloat = 0.26
        let height: CGFloat = 0.64
        let depth: CGFloat = 0.28
        let legHeight: CGFloat = 0.16
        root.addChildNode(
            tiledBox("cabinet", SCNVector3(width, height, depth), base: teak, metresPerTile: 0.7,
                at: SCNVector3(0, legHeight + height / 2, 0), chamfer: 0.008))
        // Grille cloth in a slightly recessed look: a thin darker-toned panel in front.
        let grille = box(
            "grille", SCNVector3(width - 0.05, height - 0.07, 0.014), cloth, at: SCNVector3(0, legHeight + height / 2, depth / 2 + 0.003),
            chamfer: 0.003)
        grille.geometry?.firstMaterial?.multiply.contents = NSColor(srgbRed: 0.62, green: 0.55, blue: 0.46, alpha: 1)
        root.addChildNode(grille)
        for (sx, sz) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
            let leg = SCNCone(topRadius: 0.016, bottomRadius: 0.009, height: legHeight)
            leg.firstMaterial = teak
            let node = SCNNode(geometry: leg)
            node.position = SCNVector3(CGFloat(sx) * (width / 2 - 0.035), legHeight / 2, CGFloat(sz) * (depth / 2 - 0.035))
            node.eulerAngles = SCNVector3(-CGFloat(sz) * 0.09, 0, CGFloat(sx) * 0.09)
            root.addChildNode(node)
        }
        root.position = SCNVector3(x, 0, 0.0)
        root.eulerAngles = SCNVector3(0, yaw, 0)
        return root
    }

    // MARK: Rug

    static func buildRug(_ m: ListeningRoomMaterials) -> SCNNode {
        let root = SCNNode()
        root.name = "rug"
        let width: CGFloat = 2.7
        let depth: CGFloat = 1.9
        let thickness: CGFloat = 0.012
        let base = m.material("lr.rug", m.weave, normal: 1.0)
        func part(_ name: String, _ size: SCNVector3, _ at: SCNVector3, tint: NSColor?) -> SCNNode {
            let material = base.copy() as! SCNMaterial
            let tiling = SCNMatrix4MakeScale(size.x / 0.32, size.z / 0.32, 1)
            for property in [material.diffuse, material.roughness, material.normal] { property.contentsTransform = tiling }
            if let tint { material.multiply.contents = tint }
            let node = box(name, size, material, at: at, chamfer: 0.003)
            return node
        }
        root.addChildNode(part("rug field", SCNVector3(width, thickness, depth), SCNVector3(0, thickness / 2, 0), tint: nil))
        let rust = NSColor(srgbRed: 0.84, green: 0.55, blue: 0.40, alpha: 1)
        let deep = NSColor(srgbRed: 0.42, green: 0.50, blue: 0.52, alpha: 1)
        let inset: CGFloat = 0.12
        let band: CGFloat = 0.07
        let top = thickness + 0.0015
        // Border stripes: two bands following the rug edge.
        for (offset, tint) in [(inset, rust), (inset + 0.16, deep)] {
            let w = width - 2 * offset
            let d = depth - 2 * offset
            root.addChildNode(part("stripe n", SCNVector3(w, 0.003, band), SCNVector3(0, top, -d / 2 + band / 2), tint: tint))
            root.addChildNode(part("stripe s", SCNVector3(w, 0.003, band), SCNVector3(0, top, d / 2 - band / 2), tint: tint))
            root.addChildNode(part("stripe w", SCNVector3(band, 0.003, d - 2 * band), SCNVector3(-w / 2 + band / 2, top, 0), tint: tint))
            root.addChildNode(part("stripe e", SCNVector3(band, 0.003, d - 2 * band), SCNVector3(w / 2 - band / 2, top, 0), tint: tint))
        }
        root.position = SCNVector3(0.35, 0, 1.45)
        return root
    }
}
