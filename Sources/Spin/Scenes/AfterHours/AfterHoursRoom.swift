// After Hours: shell of the room, the window, the blinds and the city outside.
import AppKit
import SceneKit

enum AfterHoursBuild {
    static func box(
        _ w: CGFloat, _ h: CGFloat, _ l: CGFloat, material: SCNMaterial, at position: SCNVector3,
        chamfer: CGFloat = 0, name: String? = nil
    ) -> SCNNode {
        let geometry = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.position = position
        node.name = name
        return node
    }

    /// A copy of `material` whose texture repeats `u` x `v` times over its surface.
    static func retiled(_ material: SCNMaterial, u: CGFloat, v: CGFloat) -> SCNMaterial {
        let copy = material.copy() as! SCNMaterial
        let transform = SCNMatrix4MakeScale(u, v, 1)
        for property in [copy.diffuse, copy.roughness, copy.metalness, copy.normal, copy.emission] {
            property.contentsTransform = transform
        }
        return copy
    }
}

enum AfterHoursRoom {
    /// Builds the room. Returns the root node plus the nodes other parts want to reach.
    static func build() -> (root: SCNNode, blinds: SCNNode) {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "room"
        let plaster = AfterHoursMaterials.plaster(name: "ah.plaster")
        let hw = L.roomHalfWidth

        // Floor and ceiling.
        let floor = SCNPlane(width: hw * 2, height: 6)
        floor.firstMaterial = AfterHoursMaterials.floor()
        let floorNode = SCNNode(geometry: floor)
        floorNode.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        floorNode.position = SCNVector3(0, 0, 0)
        root.addChildNode(floorNode)

        let ceiling = SCNPlane(width: hw * 2, height: 6)
        ceiling.firstMaterial = AfterHoursMaterials.ceiling()
        let ceilingNode = SCNNode(geometry: ceiling)
        ceilingNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        ceilingNode.position = SCNVector3(0, L.ceilingY, 0)
        ceilingNode.castsShadow = false
        root.addChildNode(ceilingNode)

        // Side walls.
        for side in [-1.0, 1.0] as [CGFloat] {
            let wall = SCNPlane(width: 6, height: L.ceilingY)
            wall.firstMaterial = AfterHoursBuild.retiled(plaster, u: 3, v: 1.4)
            let node = SCNNode(geometry: wall)
            node.eulerAngles = SCNVector3(0, -side * CGFloat.pi / 2, 0)
            node.position = SCNVector3(side * hw, L.ceilingY / 2, 0)
            root.addChildNode(node)
        }

        // Back wall in four pieces around the window.
        let t = L.wallThickness
        let z = L.wallZ - t / 2
        func piece(minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
            let w = maxX - minX
            let h = maxY - minY
            let material = AfterHoursBuild.retiled(plaster, u: w / 1.8, v: h / 1.8)
            root.addChildNode(
                AfterHoursBuild.box(
                    w, h, t, material: material, at: SCNVector3((minX + maxX) / 2, (minY + maxY) / 2, z)))
        }
        piece(minX: -hw, maxX: L.windowMinX, minY: 0, maxY: L.ceilingY)
        piece(minX: L.windowMaxX, maxX: hw, minY: 0, maxY: L.ceilingY)
        piece(minX: L.windowMinX, maxX: L.windowMaxX, minY: 0, maxY: L.windowMinY)
        piece(minX: L.windowMinX, maxX: L.windowMaxX, minY: L.windowMaxY, maxY: L.ceilingY)

        // Skirting along the back wall.
        let trim = AfterHoursMaterials.trim()
        root.addChildNode(
            AfterHoursBuild.box(
                hw * 2, 0.11, 0.02, material: trim, at: SCNVector3(0, 0.055, L.wallZ + 0.01)))

        // Window frame, mullion and sill.
        let frameDepth: CGFloat = 0.07
        let fz = L.wallZ - frameDepth / 2 + 0.005
        let ww = L.windowMaxX - L.windowMinX
        let wh = L.windowMaxY - L.windowMinY
        let cx = (L.windowMinX + L.windowMaxX) / 2
        let cy = (L.windowMinY + L.windowMaxY) / 2
        let bar: CGFloat = 0.055
        root.addChildNode(AfterHoursBuild.box(ww, bar, frameDepth, material: trim, at: SCNVector3(cx, L.windowMaxY - bar / 2, fz)))
        root.addChildNode(AfterHoursBuild.box(ww, bar, frameDepth, material: trim, at: SCNVector3(cx, L.windowMinY + bar / 2, fz)))
        for x in [L.windowMinX + bar / 2, L.windowMaxX - bar / 2] {
            root.addChildNode(AfterHoursBuild.box(bar, wh, frameDepth, material: trim, at: SCNVector3(x, cy, fz)))
        }
        root.addChildNode(AfterHoursBuild.box(0.04, wh - bar, frameDepth * 0.6, material: trim, at: SCNVector3(cx, cy, fz)))
        root.addChildNode(AfterHoursBuild.box(ww - bar, 0.03, frameDepth * 0.6, material: trim, at: SCNVector3(cx, L.windowMinY + wh * 0.30, fz)))
        root.addChildNode(
            AfterHoursBuild.box(ww + 0.16, 0.04, 0.13, material: trim, at: SCNVector3(cx, L.windowMinY - 0.02, L.wallZ + 0.045)))

        // City: an emissive card far outside.
        let cityMaterial = PBR.material(
            "ah.city", albedo: NSColor.black, roughness: 1.0, emission: AfterHoursMaterials.city())
        cityMaterial.emission.intensity = 1.5
        cityMaterial.emission.mipFilter = .linear
        let city = SCNPlane(width: L.citySize.width, height: L.citySize.height)
        city.firstMaterial = cityMaterial
        let cityNode = SCNNode(geometry: city)
        cityNode.position = L.cityCenter
        cityNode.castsShadow = false
        cityNode.name = "city"
        root.addChildNode(cityNode)

        let blinds = buildBlinds(centerX: cx, width: ww - bar * 2 - 0.02)
        root.addChildNode(blinds)
        return (root, blinds)
    }

    /// Venetian blind, lowered over the upper part of the window, slats tilted open.
    private static func buildBlinds(centerX: CGFloat, width: CGFloat) -> SCNNode {
        typealias L = AfterHoursLayout
        let group = SCNNode()
        group.name = "blinds"
        let material = AfterHoursMaterials.blind()
        let slat = SCNBox(width: width, height: 0.004, length: 0.052, chamferRadius: 0.001)
        slat.firstMaterial = material
        let top = L.windowMaxY - 0.07
        let bottom: CGFloat = 1.38
        let pitch: CGFloat = 0.040
        let count = Int((top - bottom) / pitch)
        for index in 0...count {
            let node = SCNNode(geometry: slat)
            node.position = SCNVector3(centerX, top - CGFloat(index) * pitch, L.wallZ - 0.04)
            node.eulerAngles = SCNVector3(0.62, 0, 0)
            group.addChildNode(node)
        }
        let head = AfterHoursBuild.box(width, 0.05, 0.06, material: AfterHoursMaterials.darkMetal(), at: SCNVector3(centerX, L.windowMaxY - 0.045, L.wallZ - 0.04))
        group.addChildNode(head)
        let rail = AfterHoursBuild.box(width, 0.014, 0.03, material: AfterHoursMaterials.darkMetal(), at: SCNVector3(centerX, bottom - 0.03, L.wallZ - 0.04))
        group.addChildNode(rail)
        let cordMaterial = PBR.material("ah.cord", albedo: NSColor(srgbRed: 0.12, green: 0.13, blue: 0.14, alpha: 1), roughness: 0.7)
        for x in [centerX - width * 0.36, centerX + width * 0.36] {
            let height = top - bottom + 0.05
            group.addChildNode(
                AfterHoursBuild.box(0.004, height, 0.004, material: cordMaterial, at: SCNVector3(x, (top + bottom) / 2 - 0.02, L.wallZ - 0.015)))
        }
        return group
    }
}
