// PACKAGE: turntable. The tonearm: geometry, rest/lift poses and the yaw maths.
import AppKit
import SceneKit

struct TurntableTonearm {
    /// Static parts: pivot post, armrest, cue lever.
    let fixed: SCNNode
    /// Rotates about +Y at the pivot. The arm points along local +Z.
    let yaw: SCNNode
    /// Child of `yaw`. Rotation about local X lifts (negative) or lowers the stylus end.
    let pitch: SCNNode

    // MARK: Pose maths

    /// Pivot to stylus tip, along the arm.
    static let effectiveLength: CGFloat = 0.254
    static let stylusDrop: CGFloat = 0.029
    /// Resting yaw on the armrest (arm almost parallel to the plinth side).
    static let restYaw: CGFloat = 0.1396
    static let restPitch: CGFloat = -0.05
    static let liftPitch: CGFloat = -0.075
    static let playPitch: CGFloat = 0

    static func stylusRadius(forProgress progress: Double) -> CGFloat {
        let p = CGFloat(max(0, min(1, progress.isFinite ? progress : 0)))
        return 0.146 + (0.062 - 0.146) * p
    }

    /// Arm yaw (about +Y) that puts the stylus on the groove at `progress`.
    static func yaw(forProgress progress: Double) -> CGFloat {
        let pivot = RigMetrics.tonearmPivot
        let centre = RigMetrics.recordCenter
        let dx = centre.x - pivot.x
        let dz = centre.z - pivot.z
        let distance = (dx * dx + dz * dz).squareRoot()
        let toCentre = atan2(dx, dz)
        let r = stylusRadius(forProgress: progress)
        let l = effectiveLength
        let cosine = max(-1, min(1, (l * l + distance * distance - r * r) / (2 * l * distance)))
        return toCentre + acos(cosine)
    }

    // MARK: Geometry

    static func build() -> TurntableTonearm {
        typealias A = TurntableAssets
        let pivot = RigMetrics.tonearmPivot
        let fixed = SCNNode()
        fixed.name = "tonearmFixed"

        // Pivot post and base.
        let base = SCNCylinder(radius: 0.027, height: 0.006)
        TurntableKit.add(base, A.blackMetal, to: fixed, name: "tonearmBase", at: SCNVector3(pivot.x, 0.065, pivot.z))
        let post = SCNCylinder(radius: 0.0165, height: 0.0485)
        TurntableKit.add(post, A.satinAluminium, to: fixed, name: "tonearmPost", at: SCNVector3(pivot.x, 0.0885, pivot.z))
        let collar = SCNCylinder(radius: 0.0195, height: 0.004)
        TurntableKit.add(collar, A.chrome, to: fixed, name: "tonearmCollar", at: SCNVector3(pivot.x, 0.0735, pivot.z))

        // Armrest where the arm parks (arm length 0.19 from the pivot at rest).
        let rx = pivot.x + 0.19 * sin(restYaw)
        let rz = pivot.z + 0.19 * cos(restYaw)
        let restPost = SCNCylinder(radius: 0.0036, height: 0.058)
        TurntableKit.add(restPost, A.chrome, to: fixed, name: "armrestPost", at: SCNVector3(rx, 0.091, rz))
        let cradle = SCNBox(width: 0.013, height: 0.003, length: 0.007, chamferRadius: 0.001)
        let cradleNode = TurntableKit.add(cradle, A.rubber, to: fixed, name: "armrestCradle", at: SCNVector3(rx, 0.1215, rz))
        cradleNode.eulerAngles.y = restYaw

        // Cue lever beside the arm.
        let cueBase = SCNBox(width: 0.020, height: 0.006, length: 0.034, chamferRadius: 0.0015)
        TurntableKit.add(cueBase, A.blackMetal, to: fixed, name: "cueBase", at: SCNVector3(0.208, 0.065, -0.012))
        let cueRod = SCNCylinder(radius: 0.0016, height: 0.030)
        let cueNode = TurntableKit.add(cueRod, A.chrome, to: fixed, name: "cueLever", at: SCNVector3(0.208, 0.0715, 0.004))
        cueNode.eulerAngles.x = .pi / 2
        TurntableKit.add(SCNSphere(radius: 0.0028), A.accent, to: fixed, name: "cueKnob", at: SCNVector3(0.208, 0.0715, 0.019))

        // Yaw node, gimbal yoke on top of the post.
        let yaw = SCNNode()
        yaw.name = "tonearmYaw"
        yaw.position = pivot
        let yoke = SCNCylinder(radius: 0.0175, height: 0.007)
        TurntableKit.add(yoke, A.blackMetal, to: yaw, name: "yoke", at: SCNVector3(0, -0.0045, 0))
        for side: CGFloat in [-1, 1] {
            let ear = SCNBox(width: 0.004, height: 0.014, length: 0.016, chamferRadius: 0.0008)
            TurntableKit.add(ear, A.blackMetal, to: yaw, name: "yokeEar", at: SCNVector3(side * 0.0165, 0.0005, 0))
        }

        let pitch = SCNNode()
        pitch.name = "tonearmPitch"
        yaw.addChildNode(pitch)

        let axle = SCNCylinder(radius: 0.0035, height: 0.036)
        let axleNode = TurntableKit.add(axle, A.chrome, to: pitch, name: "axle")
        axleNode.eulerAngles.z = .pi / 2
        let barrel = SCNCylinder(radius: 0.0078, height: 0.030)
        let barrelNode = TurntableKit.add(barrel, A.satinAluminium, to: pitch, name: "barrel", at: SCNVector3(0, 0, 0.004))
        barrelNode.eulerAngles.x = .pi / 2
        let tube = SCNCylinder(radius: 0.0032, height: 0.210)
        let tubeNode = TurntableKit.add(tube, A.chrome, to: pitch, name: "armTube", at: SCNVector3(0, 0, 0.116))
        tubeNode.eulerAngles.x = .pi / 2
        let stub = SCNCylinder(radius: 0.0034, height: 0.046)
        let stubNode = TurntableKit.add(stub, A.blackMetal, to: pitch, name: "counterStub", at: SCNVector3(0, 0, -0.030))
        stubNode.eulerAngles.x = .pi / 2
        let weight = SCNCylinder(radius: 0.0185, height: 0.026)
        weight.radialSegmentCount = 40
        let weightNode = TurntableKit.add(weight, A.blackMetal, to: pitch, name: "counterweight", at: SCNVector3(0, 0, -0.040))
        weightNode.eulerAngles.x = .pi / 2
        let scale = SCNCylinder(radius: 0.0189, height: 0.0022)
        weightNode.addChildNode({
            let node = SCNNode(geometry: scale)
            scale.firstMaterial = A.accent
            node.position = SCNVector3(0, 0.0075, 0)
            return node
        }())

        // Headshell: pivots about the stylus so the tip stays on the arm axis.
        let head = SCNNode()
        head.name = "headshell"
        head.position = SCNVector3(0, 0, effectiveLength)
        head.eulerAngles.y = -0.13
        pitch.addChildNode(head)
        let shellPlate = SCNBox(width: 0.0155, height: 0.0025, length: 0.036, chamferRadius: 0.0006)
        TurntableKit.add(shellPlate, A.blackMetal, to: head, name: "shellPlate", at: SCNVector3(0, -0.001, -0.018))
        let body = SCNBox(width: 0.0155, height: 0.0115, length: 0.026, chamferRadius: 0.0008)
        TurntableKit.add(body, A.cartridge, to: head, name: "cartridge", at: SCNVector3(0, -0.0095, -0.014))
        let fingerLift = SCNCylinder(radius: 0.0012, height: 0.014)
        let fingerNode = TurntableKit.add(fingerLift, A.satinAluminium, to: head, name: "fingerLift", at: SCNVector3(0.0105, -0.0012, -0.033))
        fingerNode.eulerAngles.z = .pi / 2
        let cantilever = TurntableKit.rod(
            from: SIMD3<Float>(0, -0.0150, -0.0035), to: SIMD3<Float>(0, Float(-stylusDrop), 0), radius: 0.0006,
            material: A.satinAluminium)
        cantilever.name = "cantilever"
        head.addChildNode(cantilever)
        let stylus = SCNNode()
        stylus.name = "stylus"
        stylus.position = SCNVector3(0, -stylusDrop, 0)
        head.addChildNode(stylus)

        return TurntableTonearm(fixed: fixed, yaw: yaw, pitch: pitch)
    }
}
