// PACKAGE: turntable. STUB: keep every signature, replace the bodies.
// TODO(turntable): the real turntable, sleeve, stack and animation (spec §8.2).
import AppKit
import SceneKit

/// The turntable, the now-playing sleeve and the recents stack as one node,
/// laid out exactly as `RigMetrics` says. Shared by all three scenes.
/// No lights, no camera. Main thread only.
final class TurntableRig {
    /// Add this to a scene. Its origin sits on the supporting surface.
    let node = SCNNode()

    private let sleeveMaterial = PBR.material("stub.sleeve", albedo: NSColor.lightGray, roughness: 0.8)
    private let stackMaterial = PBR.material("stub.stack", albedo: NSColor.gray, roughness: 0.8)

    init() {
        node.name = "rig"
        // Placeholder volumes with the true footprint so rooms can frame cameras.
        let plinth = SCNBox(
            width: RigMetrics.plinthWidth, height: RigMetrics.plinthTopY, length: RigMetrics.plinthDepth,
            chamferRadius: 0.006)
        plinth.firstMaterial = PBR.material("stub.plinth", albedo: NSColor.brown, roughness: 0.6)
        let plinthNode = SCNNode(geometry: plinth)
        plinthNode.position = SCNVector3(0, RigMetrics.plinthTopY / 2, 0)
        node.addChildNode(plinthNode)

        let record = SCNCylinder(radius: RigMetrics.recordRadius, height: 0.004)
        record.firstMaterial = PBR.material("stub.record", albedo: NSColor.black, roughness: 0.3)
        let recordNode = SCNNode(geometry: record)
        recordNode.position = SCNVector3(
            RigMetrics.recordCenter.x, RigMetrics.recordCenter.y - 0.002, RigMetrics.recordCenter.z)
        node.addChildNode(recordNode)

        let sleeve = SCNBox(
            width: RigMetrics.sleeveSide, height: RigMetrics.sleeveSide, length: 0.004, chamferRadius: 0)
        sleeve.firstMaterial = sleeveMaterial
        let sleeveNode = SCNNode(geometry: sleeve)
        sleeveNode.position = RigMetrics.sleeveCenter
        sleeveNode.eulerAngles = SCNVector3(-0.17, 0.2, 0)
        node.addChildNode(sleeveNode)

        let stack = SCNBox(
            width: RigMetrics.sleeveSide, height: 0.02, length: RigMetrics.sleeveSide, chamferRadius: 0)
        stack.firstMaterial = stackMaterial
        let stackNode = SCNNode(geometry: stack)
        stackNode.position = SCNVector3(RigMetrics.stackCenter.x, 0.01, RigMetrics.stackCenter.z)
        node.addChildNode(stackNode)
    }

    /// Update art, recents, spin and tonearm. Same rules as `SpinScene.apply`.
    /// Ignores `input.framing` and `input.transparent` (those belong to the scene).
    func apply(_ input: SceneInput, animated: Bool) {
        sleeveMaterial.diffuse.contents = input.artwork?.image ?? NSColor.lightGray
        stackMaterial.diffuse.contents = input.recents.first?.image ?? NSColor.gray
    }
}
