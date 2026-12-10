import AppKit
import Metal
import SceneKit
import XCTest

@testable import Spin

final class TurntableRigTests: XCTestCase {
    private func cover(_ id: String, shade: CGFloat = 0.5) -> Cover {
        let image = TextureKit.draw(width: 8, height: 8) { context in
            context.setFillColor(NSColor(white: shade, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return Cover(id: id, image: image)
    }

    private func input(
        spinning: Bool = true, progress: Double = 0.35, artwork: Cover? = nil, recents: [Cover] = []
    ) -> SceneInput {
        SceneInput(
            isSpinning: spinning, artwork: artwork, recents: recents, framing: .mid, transparent: false,
            progress: progress)
    }

    private func find(_ rig: TurntableRig, _ name: String) -> SCNNode {
        guard let node = rig.node.childNode(withName: name, recursively: true) else {
            XCTFail("missing node \(name)")
            return SCNNode()
        }
        return node
    }

    private func distanceToRecordCentre(_ position: SCNVector3) -> CGFloat {
        let dx = position.x - RigMetrics.recordCenter.x
        let dz = position.z - RigMetrics.recordCenter.z
        return (dx * dx + dz * dz).squareRoot()
    }

    // MARK: Geometry

    func testGeometryStaysInsideFootprint() {
        let rig = TurntableRig()
        rig.apply(input(artwork: cover("a"), recents: (0..<5).map { cover("r\($0)") }), animated: false)
        let box = rig.node.boundingBox
        XCTAssertGreaterThanOrEqual(box.min.x, -RigMetrics.footprintWidth / 2)
        XCTAssertLessThanOrEqual(box.max.x, RigMetrics.footprintWidth / 2)
        XCTAssertGreaterThanOrEqual(box.min.z, -RigMetrics.footprintDepth / 2)
        XCTAssertLessThanOrEqual(box.max.z, RigMetrics.footprintDepth / 2)
        XCTAssertGreaterThanOrEqual(box.min.y, -0.0001)
        XCTAssertLessThanOrEqual(box.max.y, RigMetrics.footprintHeight)
        // The box must also be a real extent, not an empty one.
        XCTAssertGreaterThan(box.max.x - box.min.x, 1.0)
    }

    func testPlinthAndFixedPositions() {
        let rig = TurntableRig()
        rig.apply(input(), animated: false)
        let plinth = find(rig, "plinth")
        let plate = find(rig, "plate")
        let plateTop = plate.worldPosition.y + 0.002
        XCTAssertEqual(plateTop, RigMetrics.plinthTopY, accuracy: 0.0005)
        XCTAssertEqual(plinth.worldPosition.x, 0, accuracy: 1e-6)
        XCTAssertEqual((plinth.geometry as? SCNBox)?.width ?? 0, RigMetrics.plinthWidth, accuracy: 1e-6)
        XCTAssertEqual((plinth.geometry as? SCNBox)?.length ?? 0, RigMetrics.plinthDepth, accuracy: 1e-6)

        let record = find(rig, "record")
        XCTAssertEqual(record.worldPosition.x, RigMetrics.recordCenter.x, accuracy: 1e-5)
        XCTAssertEqual(record.worldPosition.z, RigMetrics.recordCenter.z, accuracy: 1e-5)
        let recordHeight = (record.geometry as? SCNCylinder)?.height ?? 0
        XCTAssertEqual(record.worldPosition.y + recordHeight / 2, RigMetrics.recordCenter.y, accuracy: 1e-5)
        XCTAssertEqual((record.geometry as? SCNCylinder)?.radius ?? 0, RigMetrics.recordRadius, accuracy: 1e-6)
        let label = find(rig, "label")
        XCTAssertEqual((label.geometry as? SCNCylinder)?.radius ?? 0, RigMetrics.labelRadius, accuracy: 1e-6)

        let yaw = find(rig, "tonearmYaw")
        XCTAssertEqual(yaw.worldPosition.x, RigMetrics.tonearmPivot.x, accuracy: 1e-6)
        XCTAssertEqual(yaw.worldPosition.y, RigMetrics.tonearmPivot.y, accuracy: 1e-6)
        XCTAssertEqual(yaw.worldPosition.z, RigMetrics.tonearmPivot.z, accuracy: 1e-6)
        XCTAssertNotNil(yaw.childNode(withName: "tonearmPitch", recursively: false), "yaw contains the pitch node")
    }

    func testSleeveAndStackPlacement() {
        let rig = TurntableRig()
        rig.apply(input(artwork: cover("a"), recents: (0..<5).map { cover("r\($0)") }), animated: false)
        let sleeve = find(rig, "sleeve")
        XCTAssertEqual(sleeve.worldPosition.x, RigMetrics.sleeveCenter.x, accuracy: 0.002)
        XCTAssertEqual(sleeve.worldPosition.y, RigMetrics.sleeveCenter.y, accuracy: 0.002)
        XCTAssertEqual(sleeve.worldPosition.z, RigMetrics.sleeveCenter.z, accuracy: 0.002)
        let (low, high) = sleeve.boundingBox
        let corners = [SCNVector3(low.x, low.y, low.z), SCNVector3(high.x, high.y, high.z),
                       SCNVector3(low.x, high.y, low.z), SCNVector3(high.x, low.y, high.z)]
        for corner in corners {
            let world = sleeve.convertPosition(corner, to: rig.node)
            XCTAssertGreaterThanOrEqual(world.x, -0.70)
            XCTAssertLessThanOrEqual(world.x, -0.25)
        }
        // Lean back about 10 degrees: the top is further back than the bottom.
        let top = sleeve.convertPosition(SCNVector3(0, RigMetrics.sleeveSide / 2, 0), to: rig.node)
        let bottom = sleeve.convertPosition(SCNVector3(0, -RigMetrics.sleeveSide / 2, 0), to: rig.node)
        let leanDegrees = atan2(bottom.z - top.z, top.y - bottom.y) * 180 / .pi
        XCTAssertEqual(leanDegrees, 10, accuracy: 0.5)

        let stack = find(rig, "recentsStack")
        XCTAssertEqual(stack.worldPosition.x, RigMetrics.stackCenter.x, accuracy: 1e-6)
        for index in 0..<5 {
            let slot = find(rig, "stackSleeve\(index)")
            XCTAssertFalse(slot.isHidden)
            let (a, b) = slot.boundingBox
            for corner in [SCNVector3(a.x, a.y, a.z), SCNVector3(b.x, b.y, b.z), SCNVector3(a.x, a.y, b.z), SCNVector3(b.x, a.y, a.z)] {
                let world = slot.convertPosition(corner, to: rig.node)
                XCTAssertGreaterThanOrEqual(world.x, 0.25)
                XCTAssertLessThanOrEqual(world.x, 0.70)
            }
        }
        // Newest on top.
        XCTAssertGreaterThan(find(rig, "stackSleeve0").position.y, find(rig, "stackSleeve4").position.y)
    }

    func testStackCountFollowsRecents() {
        let rig = TurntableRig()
        for count in [0, 3, 5, 1, 0] {
            rig.apply(input(recents: (0..<count).map { cover("r\($0)") }), animated: false)
            let visible = (0..<5).filter { !find(rig, "stackSleeve\($0)").isHidden }
            XCTAssertEqual(visible.count, count, "recents \(count)")
        }
        rig.apply(input(recents: (0..<9).map { cover("r\($0)") }), animated: false)
        XCTAssertEqual((0..<5).filter { !find(rig, "stackSleeve\($0)").isHidden }.count, 5)
    }

    // MARK: Tonearm

    func testTonearmFinalPoses() {
        let rig = TurntableRig()
        let yaw = find(rig, "tonearmYaw")
        let pitch = find(rig, "tonearmPitch")
        let stylus = find(rig, "stylus")
        for (progress, radius) in [(0.0, 0.146), (1.0, 0.062), (0.5, 0.104)] {
            rig.apply(input(spinning: true, progress: progress), animated: false)
            XCTAssertEqual(yaw.eulerAngles.y, TurntableTonearm.yaw(forProgress: progress), accuracy: 1e-4)
            XCTAssertEqual(pitch.eulerAngles.x, 0, accuracy: 1e-5)
            XCTAssertEqual(distanceToRecordCentre(stylus.worldPosition), CGFloat(radius), accuracy: 0.0015, "progress \(progress)")
            XCTAssertEqual(stylus.worldPosition.y, RigMetrics.recordCenter.y, accuracy: 0.0015, "stylus on the groove")
        }
        rig.apply(input(spinning: false, progress: 0.5), animated: false)
        XCTAssertEqual(yaw.eulerAngles.y, TurntableTonearm.restYaw, accuracy: 1e-4)
        XCTAssertLessThan(pitch.eulerAngles.x, 0, "parked arm is lifted on its rest")
        XCTAssertGreaterThan(distanceToRecordCentre(stylus.worldPosition), RigMetrics.recordRadius + 0.02)
        XCTAssertNil(yaw.action(forKey: "turntable.arm.yaw"))
    }

    func testTonearmAnimatesToTheSameFinalPose() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let rig = TurntableRig()
        let scene = SCNScene()
        scene.rootNode.addChildNode(rig.node)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        let size = CGSize(width: 32, height: 32)
        rig.apply(input(spinning: false), animated: false)
        _ = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
        rig.apply(input(spinning: true, progress: 0.7), animated: true)
        var clock = 1.0 / 30
        while clock < 4 {
            _ = renderer.snapshot(atTime: clock, with: size, antialiasingMode: .none)
            clock += 1.0 / 30
        }
        let yaw = find(rig, "tonearmYaw").presentation
        XCTAssertEqual(yaw.eulerAngles.y, TurntableTonearm.yaw(forProgress: 0.7), accuracy: 1e-3)
        XCTAssertEqual(find(rig, "tonearmPitch").presentation.eulerAngles.x, 0, accuracy: 1e-3)
    }

    func testYawMathHitsRadii() {
        XCTAssertEqual(TurntableTonearm.stylusRadius(forProgress: 0), 0.146, accuracy: 1e-9)
        XCTAssertEqual(TurntableTonearm.stylusRadius(forProgress: 1), 0.062, accuracy: 1e-9)
        XCTAssertEqual(TurntableTonearm.stylusRadius(forProgress: 7), 0.062, accuracy: 1e-9)
        XCTAssertEqual(TurntableTonearm.stylusRadius(forProgress: .nan), 0.146, accuracy: 1e-9)
        XCTAssertGreaterThan(TurntableTonearm.yaw(forProgress: 0), TurntableTonearm.yaw(forProgress: 1))
    }

    // MARK: Spin

    func testSpinRateIsThirtyThreeAndAThirdRpm() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let rig = TurntableRig()
        let scene = SCNScene()
        scene.rootNode.addChildNode(rig.node)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        rig.apply(input(spinning: true), animated: false)
        let spin = find(rig, "spin")
        let size = CGSize(width: 32, height: 32)
        _ = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
        let before = spin.presentation.eulerAngles.y
        _ = renderer.snapshot(atTime: 0.3, with: size, antialiasingMode: .none)
        let after = spin.presentation.eulerAngles.y
        var delta = after - before
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        let expected = -RigMetrics.platterRadiansPerSecond * 0.3  // clockwise seen from above
        XCTAssertEqual(delta, CGFloat(expected), accuracy: abs(CGFloat(expected)) * 0.01)
        XCTAssertEqual(spin.position.x, RigMetrics.recordCenter.x, accuracy: 1e-6)
        XCTAssertEqual(spin.position.z, RigMetrics.recordCenter.z, accuracy: 1e-6)
    }

    func testSpinUpIsEasedThenSteady() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let rig = TurntableRig()
        let scene = SCNScene()
        scene.rootNode.addChildNode(rig.node)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        let spin = find(rig, "spin")
        let size = CGSize(width: 32, height: 32)
        rig.apply(input(spinning: false), animated: false)
        _ = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
        rig.apply(input(spinning: true), animated: true)
        var angles: [Double: CGFloat] = [:]
        var clock = 1.0 / 30
        while clock < 3.0 {
            _ = renderer.snapshot(atTime: clock, with: size, antialiasingMode: .none)
            angles[(clock * 30).rounded()] = spin.presentation.eulerAngles.y
            clock += 1.0 / 30
        }
        func unwrapped(_ from: Double, _ to: Double) -> Double {
            var d = Double((angles[to] ?? 0) - (angles[from] ?? 0))
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            return d
        }
        // Slow in the first 0.2 s, full speed by 2.0 s.
        XCTAssertLessThan(abs(unwrapped(1, 7)), RigMetrics.platterRadiansPerSecond * 0.2 * 0.5)
        XCTAssertEqual(abs(unwrapped(60, 69)), RigMetrics.platterRadiansPerSecond * 0.3, accuracy: RigMetrics.platterRadiansPerSecond * 0.3 * 0.02)
    }

    // MARK: Diffing

    func testApplyIsIdempotentAndDiffsTextures() {
        let rig = TurntableRig()
        let first = cover("a", shade: 0.3)
        let recents = [cover("r1", shade: 0.4), cover("r2", shade: 0.6)]
        let state = input(artwork: first, recents: recents)
        rig.apply(state, animated: false)
        let sleeveMaterial = find(rig, "sleeve").geometry!.materials[0]
        let labelMaterial = find(rig, "label").geometry!.materials[1]
        let topMaterial = find(rig, "stackSleeve0").geometry!.materials[4]
        let sleeveImage = sleeveMaterial.diffuse.contents as AnyObject
        let labelImage = labelMaterial.diffuse.contents as AnyObject
        let stackImage = topMaterial.diffuse.contents as AnyObject
        let yaw = find(rig, "tonearmYaw").eulerAngles.y

        rig.apply(state, animated: false)
        rig.apply(state, animated: true)
        XCTAssertTrue(sleeveMaterial.diffuse.contents as AnyObject === sleeveImage)
        XCTAssertTrue(labelMaterial.diffuse.contents as AnyObject === labelImage, "label is not regenerated")
        XCTAssertTrue(topMaterial.diffuse.contents as AnyObject === stackImage)
        XCTAssertEqual(find(rig, "tonearmYaw").eulerAngles.y, yaw, accuracy: 1e-9)
        XCTAssertNil(find(rig, "tonearmYaw").action(forKey: "turntable.arm.yaw"))

        // Same id with a different image object: still no swap.
        var same = state
        same.artwork = cover("a", shade: 0.9)
        rig.apply(same, animated: false)
        XCTAssertTrue(sleeveMaterial.diffuse.contents as AnyObject === sleeveImage)

        // A new id swaps, and never goes blank.
        var changed = state
        changed.artwork = cover("b", shade: 0.9)
        rig.apply(changed, animated: false)
        XCTAssertNotNil(sleeveMaterial.diffuse.contents)
        XCTAssertFalse(sleeveMaterial.diffuse.contents as AnyObject === sleeveImage)
        XCTAssertFalse(labelMaterial.diffuse.contents as AnyObject === labelImage)
    }

    func testNoArtworkShowsPlainSleeveAndLabel() {
        let rig = TurntableRig()
        rig.apply(input(artwork: cover("a")), animated: false)
        let sleeve = find(rig, "sleeve").geometry!.materials[0]
        let withArt = sleeve.diffuse.contents as AnyObject
        rig.apply(input(artwork: nil), animated: false)
        XCTAssertNotNil(sleeve.diffuse.contents)
        XCTAssertFalse(sleeve.diffuse.contents as AnyObject === withArt)
    }

    func testPilotLightFollowsSpin() {
        let rig = TurntableRig()
        let pilot = find(rig, "pilot").geometry!.firstMaterial!
        rig.apply(input(spinning: true), animated: false)
        let on = pilot.emission.intensity
        rig.apply(input(spinning: false), animated: false)
        XCTAssertGreaterThan(on, pilot.emission.intensity * 10)
    }

    func testRigHasNoLightsOrCamera() {
        let rig = TurntableRig()
        var found = false
        rig.node.enumerateHierarchy { node, _ in if node.light != nil || node.camera != nil { found = true } }
        XCTAssertFalse(found)
    }

    func testSecondRigIsCheap() {
        _ = TurntableRig()
        let started = Date()
        for _ in 0..<5 { _ = TurntableRig() }
        // Generous for a debug build; the release budget is 0.03 s each.
        XCTAssertLessThan(Date().timeIntervalSince(started) / 5, 0.25)
    }
}
