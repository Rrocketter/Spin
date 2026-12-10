// PACKAGE: turntable. The now-playing sleeve on its easel and the recents stack.
import AppKit
import SceneKit

struct TurntableSleeveStand {
    let root: SCNNode
    let frontMaterial: SCNMaterial

    static let lean: CGFloat = 10 * .pi / 180
    static let turn: CGFloat = 14 * .pi / 180

    static func build() -> TurntableSleeveStand {
        typealias A = TurntableAssets
        let side = RigMetrics.sleeveSide
        let half = side / 2
        let root = SCNNode()
        root.name = "sleeveStand"
        let c = RigMetrics.sleeveCenter
        // Yaw frame stands on the surface under the sleeve's centre.
        root.position = SCNVector3(c.x, 0, c.z)
        root.eulerAngles.y = turn

        let front = PBR.material("turntable.sleeveFront", albedo: A.plainSleeve, roughness: 0.5)
        let box = SCNBox(width: side, height: side, length: 0.003, chamferRadius: 0)
        box.materials = [front, A.sleeveEdge, A.sleeveBack, A.sleeveEdge, A.sleeveEdge, A.sleeveEdge]
        let leanNode = SCNNode(geometry: box)
        leanNode.name = "sleeve"
        leanNode.position = SCNVector3(0, c.y, 0)
        leanNode.eulerAngles.x = -lean
        root.addChildNode(leanNode)

        // Ledge the lower edge rests on, and two rear struts.
        let edgeY = c.y - half * cos(lean)
        let edgeZ = half * sin(lean)
        let ledge = SCNBox(width: side + 0.012, height: edgeY - 0.0004, length: 0.030, chamferRadius: 0.0015)
        TurntableKit.add(ledge, A.easelWood, to: root, name: "easelLedge", at: SCNVector3(0, (edgeY - 0.0004) / 2, edgeZ + 0.004))
        let lip = SCNBox(width: side + 0.012, height: edgeY + 0.008, length: 0.004, chamferRadius: 0.001)
        TurntableKit.add(lip, A.easelWood, to: root, name: "easelLip", at: SCNVector3(0, (edgeY + 0.008) / 2, edgeZ + 0.021))
        for x: Float in [-0.085, 0.085] {
            let strutTop = SIMD3<Float>(x, Float(c.y - 0.02), Float(0.02 * sin(lean) - 0.0045))
            let strutFoot = SIMD3<Float>(x, 0.004, -0.125)
            let strut = TurntableKit.rod(from: strutFoot, to: strutTop, radius: 0.003, material: A.easelWood)
            strut.name = "easelStrut"
            root.addChildNode(strut)
        }
        return TurntableSleeveStand(root: root, frontMaterial: front)
    }
}

struct TurntableRecentsStack {
    let root: SCNNode
    /// Index 0 is the newest, on top.
    let slots: [SCNNode]
    let topMaterials: [SCNMaterial]

    static let maxCount = 5
    static let thickness: CGFloat = 0.004

    /// Fixed (dx, dz, degrees) per slot from the top of the pile. Lower sleeves
    /// slide toward the viewer so a strip of each cover stays visible.
    private static let offsets: [(CGFloat, CGFloat, CGFloat)] = [
        (0.003, -0.026, 1.5), (-0.011, -0.010, -4.0), (0.013, 0.004, 3.5), (-0.008, 0.017, -5.0), (0.011, 0.030, 4.5),
    ]

    /// Position of slot `index` (0 = newest) in a pile of `count` sleeves.
    static func layout(index: Int, count: Int) -> (position: SCNVector3, angle: CGFloat) {
        let o = offsets[index]
        let fromBottom = count - 1 - index
        let y = thickness * (CGFloat(fromBottom) + 0.5)
        return (SCNVector3(o.0, y, o.1), o.2 * .pi / 180)
    }

    static func build() -> TurntableRecentsStack {
        typealias A = TurntableAssets
        let root = SCNNode()
        root.name = "recentsStack"
        root.position = SCNVector3(RigMetrics.stackCenter.x, RigMetrics.stackCenter.y, RigMetrics.stackCenter.z)
        var slots: [SCNNode] = []
        var tops: [SCNMaterial] = []
        for index in 0..<maxCount {
            let top = PBR.material("turntable.stackTop\(index)", albedo: A.plainSleeve, roughness: 0.5)
            let box = SCNBox(width: RigMetrics.sleeveSide, height: thickness, length: RigMetrics.sleeveSide, chamferRadius: 0)
            box.materials = [A.sleeveEdge, A.sleeveEdge, A.sleeveEdge, A.sleeveEdge, top, A.sleeveBack]
            let node = SCNNode(geometry: box)
            node.name = "stackSleeve\(index)"
            node.isHidden = true
            root.addChildNode(node)
            slots.append(node)
            tops.append(top)
        }
        return TurntableRecentsStack(root: root, slots: slots, topMaterials: tops)
    }

    /// Show `count` sleeves, re-stacking them from the bottom.
    func layoutSlots(count: Int) {
        for (index, node) in slots.enumerated() {
            node.isHidden = index >= count
            guard index < count else { continue }
            let placed = Self.layout(index: index, count: count)
            node.position = placed.position
            node.eulerAngles.y = placed.angle
        }
    }
}
