// PACKAGE: listening-room. The Listening Room: a bright daytime room with the turntable on a console (spec 8.4).
import AppKit
import SceneKit

final class ListeningRoomScene: SpinScene {
    let kind: SceneKind = .listeningRoom
    let scene = SCNScene()
    var pointOfView: SCNNode { cameraRig.node }

    private let rig = TurntableRig()
    private let cameraRig: ListeningRoomCameraRig

    init() {
        cameraRig = ListeningRoomCameraRig(framing: .mid)
        let materials = ListeningRoomMaterials.shared
        let root = scene.rootNode

        root.addChildNode(ListeningRoomFurniture.buildWall(materials))
        root.addChildNode(ListeningRoomFurniture.buildFloor(materials))
        root.addChildNode(ListeningRoomFurniture.buildSkirting(materials))
        root.addChildNode(ListeningRoomFurniture.buildWindow(materials))
        root.addChildNode(ListeningRoomFurniture.buildRug(materials))

        let console = ListeningRoomFurniture.buildConsole(materials)
        root.addChildNode(console)

        rig.node.position = ListeningRoomLayout.rigPosition
        root.addChildNode(rig.node)

        let top = ListeningRoomLayout.consoleTopY
        let vase = ListeningRoomDecor.buildVase(materials)
        vase.position = SCNVector3(-0.84, top, ListeningRoomLayout.consoleCenterZ - 0.08)
        root.addChildNode(vase)
        let books = ListeningRoomDecor.buildMugAndBooks(materials)
        books.position = SCNVector3(0.86, top, ListeningRoomLayout.consoleCenterZ + 0.02)
        root.addChildNode(books)

        root.addChildNode(ListeningRoomDecor.buildPrints(materials))
        root.addChildNode(ListeningRoomDecor.buildCurtains(materials))
        root.addChildNode(ListeningRoomFurniture.buildSpeaker(materials, at: -1.26, yaw: 0.12))
        root.addChildNode(ListeningRoomFurniture.buildSpeaker(materials, at: 1.26, yaw: -0.12))
        let plant = ListeningRoomDecor.buildPlant(materials)
        plant.position = SCNVector3(1.95, 0, 0.05)
        root.addChildNode(plant)

        ListeningRoomLighting.install(in: scene)
        root.addChildNode(cameraRig.node)
    }

    func apply(_ input: SceneInput, animated: Bool) {
        // transparent is always false for this scene and is ignored.
        rig.apply(input, animated: animated)
        cameraRig.move(to: input.framing, animated: animated)
    }

    func viewportDidChange(aspect: CGFloat) {
        cameraRig.viewportDidChange(aspect: aspect)
    }
}
