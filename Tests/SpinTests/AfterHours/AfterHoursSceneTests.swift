import SceneKit
import XCTest

@testable import Spin

final class AfterHoursSceneTests: XCTestCase {
    func testSideboardTopFitsTheRig() {
        XCTAssertGreaterThanOrEqual(AfterHoursLayout.boardSurface.width, RigMetrics.minimumSurface.width)
        XCTAssertGreaterThanOrEqual(AfterHoursLayout.boardSurface.height, RigMetrics.minimumSurface.height)
    }

    func testLampStandsOutsideTheRigFootprint() {
        let lamp = AfterHoursLayout.lampBase
        XCTAssertGreaterThan(abs(lamp.x) - 0.19, RigMetrics.footprintWidth / 2)
    }

    func testFramingsAreDistinct() {
        let poses = Framing.allCases.map { AfterHoursFraming.pose(for: $0) }
        for i in 0..<poses.count {
            for j in (i + 1)..<poses.count {
                XCTAssertNotEqual(poses[i], poses[j])
                XCTAssertGreaterThan(simd_distance(poses[i].position, poses[j].position), 0.5)
            }
        }
    }

    func testSceneKindAndRigPlacement() {
        let scene = AfterHoursScene()
        XCTAssertEqual(scene.kind, .afterHours)
        let rig = scene.scene.rootNode.childNode(withName: "rig", recursively: true)
        XCTAssertNotNil(rig)
        XCTAssertEqual(rig?.worldPosition.y ?? 0, AfterHoursLayout.surfaceY, accuracy: 0.0001)
        XCTAssertTrue(scene.pointOfView.camera?.wantsHDR ?? false)
    }

    func testUnanimatedFramingJumps() {
        let scene = AfterHoursScene()
        var input = SceneInput.placeholder
        for framing in Framing.allCases {
            input.framing = framing
            scene.apply(input, animated: false)
            let pose = AfterHoursFraming.pose(for: framing)
            XCTAssertLessThan(simd_distance(scene.pointOfView.simdPosition, pose.position), 0.0001)
            XCTAssertNil(scene.pointOfView.action(forKey: "afterHours.cameraMove"))
        }
    }

    func testAnimatedMoveUsesAnAction() {
        let scene = AfterHoursScene()
        var input = SceneInput.placeholder
        input.framing = .close
        scene.apply(input, animated: true)
        XCTAssertNotNil(scene.pointOfView.action(forKey: "afterHours.cameraMove"))
        // Same input again is a no-op and keeps the running move.
        scene.apply(input, animated: true)
        XCTAssertNotNil(scene.pointOfView.action(forKey: "afterHours.cameraMove"))
    }
}
