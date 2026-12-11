import SceneKit
import XCTest

@testable import Spin

final class ListeningRoomSceneTests: XCTestCase {
    private func input(_ framing: Framing) -> SceneInput {
        var value = SceneInput.placeholder
        value.framing = framing
        return value
    }

    func testConsoleTopIsLargerThanTheRigNeeds() {
        XCTAssertGreaterThanOrEqual(ListeningRoomLayout.consoleWidth, 1.6)
        XCTAssertGreaterThanOrEqual(ListeningRoomLayout.consoleDepth, 0.5)
        XCTAssertGreaterThan(ListeningRoomLayout.consoleWidth, RigMetrics.minimumSurface.width)
        XCTAssertGreaterThan(ListeningRoomLayout.consoleDepth, RigMetrics.minimumSurface.height)
    }

    func testRoomImagesAreSharedAcrossBuilds() {
        _ = ListeningRoomScene()
        _ = AfterHoursScene()
        let count = TextureCache.count
        let plaster = ListeningRoomMaterials.shared.plaster.albedo
        _ = ListeningRoomScene()
        _ = AfterHoursScene()
        XCTAssertEqual(TextureCache.count, count)
        XCTAssertTrue(ListeningRoomMaterials.shared.plaster.albedo === plaster)
        XCTAssertTrue(
            TextureCache.image("ah.city") { XCTFail("rebuilt"); return plaster } === AfterHoursMaterials.city())
    }

    func testSceneShape() {
        let room = ListeningRoomScene()
        XCTAssertEqual(room.kind, .listeningRoom)
        XCTAssertNotNil(room.pointOfView.camera)
        XCTAssertTrue(room.pointOfView.camera?.wantsHDR ?? false)
        XCTAssertNotNil(room.scene.rootNode.childNode(withName: "rig", recursively: true))
        let shadowCasters = room.scene.rootNode.childNodes(passingTest: { node, _ in node.light?.castsShadow == true })
        XCTAssertLessThanOrEqual(shadowCasters.count, 2)
    }

    func testRigSitsOnTheConsoleTop() throws {
        let room = ListeningRoomScene()
        let rig = try XCTUnwrap(room.scene.rootNode.childNode(withName: "rig", recursively: true))
        XCTAssertEqual(rig.position.y, ListeningRoomLayout.consoleTopY, accuracy: 1e-6)
        let half = RigMetrics.footprintWidth / 2
        XCTAssertLessThanOrEqual(rig.position.x + half, ListeningRoomLayout.consoleWidth / 2)
        XCTAssertGreaterThanOrEqual(rig.position.x - half, -ListeningRoomLayout.consoleWidth / 2)
    }

    func testEachFramingHasADistinctCameraTransform() {
        let room = ListeningRoomScene()
        var positions: [SCNVector3] = []
        var fields: [CGFloat] = []
        for framing in Framing.allCases {
            room.apply(input(framing), animated: false)
            positions.append(room.pointOfView.position)
            fields.append(room.pointOfView.camera?.fieldOfView ?? 0)
        }
        for i in 0..<positions.count {
            for j in (i + 1)..<positions.count {
                let dx = positions[i].x - positions[j].x
                let dy = positions[i].y - positions[j].y
                let dz = positions[i].z - positions[j].z
                XCTAssertGreaterThan(dx * dx + dy * dy + dz * dz, 0.04, "framings \(i) and \(j) are too alike")
            }
        }
        XCTAssertEqual(Set(fields).count, 3)
    }

    func testApplyIsIdempotentAndOrderIndependent() {
        let room = ListeningRoomScene()
        room.apply(input(.close), animated: false)
        let first = room.pointOfView.simdTransform
        room.apply(input(.close), animated: false)
        XCTAssertEqual(room.pointOfView.simdTransform, first)
        // Reaching Close from another framing gives the same pose (no dependence on history).
        room.apply(input(.wide), animated: false)
        room.apply(input(.close), animated: false)
        XCTAssertEqual(room.pointOfView.simdTransform, first)
    }

    func testNarrowViewportWidensTheLens() {
        let room = ListeningRoomScene()
        room.apply(input(.mid), animated: false)
        room.viewportDidChange(aspect: 1.6)
        let design = room.pointOfView.camera?.fieldOfView ?? 0
        room.viewportDidChange(aspect: 4.0 / 3.0)
        XCTAssertGreaterThan(room.pointOfView.camera?.fieldOfView ?? 0, design)
        room.viewportDidChange(aspect: 21.0 / 9.0)
        XCTAssertEqual(room.pointOfView.camera?.fieldOfView ?? 0, design, accuracy: 1e-6)
    }
}
