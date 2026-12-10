// PACKAGE: listening-room. STUB: keep the class name and the SpinScene conformance, replace the bodies.
// TODO(listening-room): the daytime room and its three framings (spec §8.4).
import AppKit
import SceneKit

final class ListeningRoomScene: SpinScene {
    let kind: SceneKind = .listeningRoom
    let scene = SCNScene()
    let pointOfView = SCNNode()
    private let rig = TurntableRig()
    private let floor = SCNNode(geometry: SCNFloor())

    init() {
        scene.background.contents = NSColor.darkGray
        scene.rootNode.addChildNode(rig.node)

        floor.geometry?.firstMaterial = PBR.material("stub.floor", albedo: NSColor.gray, roughness: 0.9)
        scene.rootNode.addChildNode(floor)

        let light = SCNNode()
        light.light = SCNLight()
        light.light?.type = .directional
        light.light?.intensity = 1200
        light.light?.castsShadow = true
        light.eulerAngles = SCNVector3(-1.0, 0.5, 0)
        scene.rootNode.addChildNode(light)
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 400
        scene.rootNode.addChildNode(ambient)

        pointOfView.camera = SCNCamera()
        pointOfView.camera?.fieldOfView = 38
        pointOfView.position = SCNVector3(0, 0.75, 1.7)
        pointOfView.look(at: SCNVector3(0, 0.12, 0))
        scene.rootNode.addChildNode(pointOfView)
    }

    func apply(_ input: SceneInput, animated: Bool) {
        scene.background.contents = input.transparent ? NSColor.clear : NSColor.darkGray
        floor.isHidden = input.transparent
        rig.apply(input, animated: animated)
    }
}
