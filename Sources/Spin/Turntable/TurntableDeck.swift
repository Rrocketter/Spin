// PACKAGE: turntable. The static turntable body and the spinning platter assembly.
import AppKit
import SceneKit

struct TurntableDeck {
    let root: SCNNode
    /// Platter, mat, record, label and spindle. Rotates about +Y through `recordCenter`.
    let spin: SCNNode
    let labelMaterial: SCNMaterial
    let pilotMaterial: SCNMaterial
    let pilot: SCNNode

    static let pilotOnIntensity: CGFloat = 3.0
    static let pilotOffIntensity: CGFloat = 0.04

    static func build() -> TurntableDeck {
        typealias A = TurntableAssets
        let root = SCNNode()
        root.name = "deck"
        let rc = RigMetrics.recordCenter

        // Feet and plinth.
        for sx: CGFloat in [-1, 1] {
            for sz: CGFloat in [-1, 1] {
                let foot = SCNCylinder(radius: 0.017, height: 0.012)
                TurntableKit.add(foot, A.rubber, to: root, name: "foot", at: SCNVector3(sx * 0.185, 0.006, sz * 0.140))
            }
        }
        let plinth = SCNBox(width: 0.45, height: 0.046, length: 0.36, chamferRadius: 0.0045)
        plinth.chamferSegmentCount = 3
        TurntableKit.add(plinth, A.wood, to: root, name: "plinth", at: SCNVector3(0, 0.035, 0))
        let plate = SCNBox(width: 0.426, height: 0.004, length: 0.336, chamferRadius: 0.001)
        TurntableKit.add(plate, A.plate, to: root, name: "plate", at: SCNVector3(0, 0.060, 0))

        // Bearing housing under the platter.
        let pedestal = SCNCylinder(radius: 0.046, height: 0.006)
        TurntableKit.add(pedestal, A.blackMetal, to: root, name: "pedestal", at: SCNVector3(rc.x, 0.065, rc.z))

        // Controls: start/stop button, pilot light, speed knob.
        let controlX: CGFloat = 0.140
        let ring = SCNCylinder(radius: 0.0125, height: 0.0016)
        TurntableKit.add(ring, A.satinAluminium, to: root, name: "buttonRing", at: SCNVector3(controlX, 0.0628, 0.147))
        let button = SCNCylinder(radius: 0.0098, height: 0.007)
        TurntableKit.add(button, A.satinAluminium, to: root, name: "startButton", at: SCNVector3(controlX, 0.0655, 0.147))

        let bezel = SCNTube(innerRadius: 0.0034, outerRadius: 0.0048, height: 0.0018)
        TurntableKit.add(bezel, A.chrome, to: root, name: "pilotBezel", at: SCNVector3(controlX, 0.0629, 0.118))
        let pilotMaterial = PBR.material(
            "turntable.pilot", albedo: TurntableKit.srgb(0.35, 0.12, 0.02), roughness: 0.3,
            emission: TurntableKit.srgb(1.0, 0.52, 0.12))
        pilotMaterial.emission.intensity = pilotOffIntensity
        let pilotNode = TurntableKit.add(
            SCNSphere(radius: 0.0034), pilotMaterial, to: root, name: "pilot", at: SCNVector3(controlX, 0.0618, 0.118))
        pilotNode.scale = SCNVector3(1, 0.55, 1)

        let knobProfile: [SIMD2<Float>] = [
            [0, 0.0135], [0.0092, 0.0135], [0.0108, 0.0122], [0.0118, 0.0105], [0.0122, 0.0], [0, 0],
        ]
        let knob = TurntableKit.add(
            TurntableKit.lathe(profile: knobProfile, segments: 40), A.satinAluminium, to: root, name: "speedKnob",
            at: SCNVector3(controlX, 0.062, 0.070))
        let marker = SCNBox(width: 0.0016, height: 0.0008, length: 0.0075, chamferRadius: 0)
        TurntableKit.add(marker, A.accent, to: knob, name: "knobMarker", at: SCNVector3(0, 0.0138, 0.0045))
        knob.eulerAngles.y = -0.5

        // Spinning assembly.
        let spin = SCNNode()
        spin.name = "spin"
        spin.position = SCNVector3(rc.x, 0, rc.z)
        root.addChildNode(spin)

        let platterProfile: [SIMD2<Float>] = [
            [0, 0.0785], [0.1520, 0.0785], [0.1565, 0.0775], [0.1580, 0.0755], [0.1580, 0.0690], [0.1568, 0.0668],
            [0.1550, 0.0662], [0, 0.0662],
        ]
        TurntableKit.add(
            TurntableKit.lathe(profile: platterProfile, segments: 96), A.aluminium, to: spin, name: "platter")
        let mat = SCNCylinder(radius: 0.1496, height: 0.004)
        mat.radialSegmentCount = 96
        TurntableKit.add(mat, A.felt, to: spin, name: "mat", at: SCNVector3(0, 0.0805, 0))
        let record = SCNCylinder(radius: RigMetrics.recordRadius, height: 0.0035)
        record.radialSegmentCount = 128
        record.materials = [A.vinylBlack, A.record, A.vinylBlack]
        let recordNode = SCNNode(geometry: record)
        recordNode.name = "record"
        recordNode.position = SCNVector3(0, rc.y - 0.00175, 0)
        spin.addChildNode(recordNode)

        // Fixed light streaks over the grooves (does not turn with the record).
        let streakPlane = SCNPlane(width: RigMetrics.recordRadius * 2, height: RigMetrics.recordRadius * 2)
        let streakNode = TurntableKit.add(
            streakPlane, A.streaks, to: root, name: "streaks", at: SCNVector3(rc.x, rc.y + 0.0004, rc.z))
        streakNode.eulerAngles.x = -.pi / 2
        streakNode.castsShadow = false
        streakNode.renderingOrder = 10

        let labelMaterial = PBR.material("turntable.label", albedo: A.cachedLabelImage(id: nil, cover: nil), roughness: 0.72)
        let label = SCNCylinder(radius: RigMetrics.labelRadius, height: 0.0007)
        label.radialSegmentCount = 72
        label.materials = [A.paperEdge, labelMaterial, A.paperEdge]
        let labelNode = SCNNode(geometry: label)
        labelNode.name = "label"
        labelNode.position = SCNVector3(0, rc.y + 0.00035, 0)
        spin.addChildNode(labelNode)

        let spindle = SCNCylinder(radius: 0.0036, height: 0.016)
        TurntableKit.add(spindle, A.chrome, to: spin, name: "spindle", at: SCNVector3(0, rc.y + 0.007, 0))
        let spindleTip = SCNSphere(radius: 0.0036)
        TurntableKit.add(spindleTip, A.chrome, to: spin, name: "spindleTip", at: SCNVector3(0, rc.y + 0.015, 0))

        return TurntableDeck(
            root: root, spin: spin, labelMaterial: labelMaterial, pilotMaterial: pilotMaterial, pilot: pilotNode)
    }
}
