import AppKit
import Metal
import SceneKit
import XCTest

@testable import Spin

final class TurntableSceneTests: XCTestCase {
    private func cover(_ id: String) -> Cover {
        Cover(id: id, image: TextureKit.draw(width: 8, height: 8) { $0.setFillColor(NSColor.orange.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) })
    }

    private func input(transparent: Bool, spinning: Bool = true) -> SceneInput {
        SceneInput(
            isSpinning: spinning, artwork: cover("a"), recents: [cover("r")], framing: .mid, transparent: transparent,
            progress: 0.4)
    }

    private func render(_ scene: TurntableScene, size: CGSize) throws -> NSBitmapImageRep {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene.scene
        renderer.pointOfView = scene.pointOfView
        renderer.autoenablesDefaultLighting = false
        let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        return NSBitmapImageRep(cgImage: cg)
    }

    func testSceneContract() {
        let scene = TurntableScene()
        XCTAssertEqual(scene.kind, .turntable)
        XCTAssertNotNil(scene.pointOfView.camera)
        scene.viewportDidChange(aspect: 1.6)
        scene.apply(input(transparent: false), animated: false)
        XCTAssertTrue(scene.scene.lightingEnvironment.contents != nil, "environment map is required for PBR")
    }

    func testTransparentModeHasClearCornersAndOpaqueRig() throws {
        let scene = TurntableScene()
        scene.viewportDidChange(aspect: 570.0 / 380.0)
        scene.apply(input(transparent: true), animated: false)
        let camera = try XCTUnwrap(scene.pointOfView.camera)
        XCTAssertFalse(camera.wantsHDR)
        XCTAssertEqual(camera.bloomIntensity, 0)
        XCTAssertEqual(camera.grainIntensity, 0)
        XCTAssertEqual(camera.vignettingIntensity, 0)
        XCTAssertEqual(camera.screenSpaceAmbientOcclusionIntensity, 0)
        XCTAssertFalse(camera.wantsDepthOfField)
        let bitmap = try render(scene, size: CGSize(width: 570, height: 380))
        let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
        for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
            XCTAssertEqual(bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 1, 0, accuracy: 0.001, "corner \(x),\(y)")
        }
        // Somewhere on the record is fully opaque.
        var opaque = 0
        for y in stride(from: 0, to: h, by: 4) { for x in stride(from: 0, to: w, by: 4) where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.999 { opaque += 1 } }
        XCTAssertGreaterThan(opaque, 500)
    }

    func testTransparentCanBeSwitchedAtRunTime() {
        let scene = TurntableScene()
        scene.apply(input(transparent: false), animated: false)
        XCTAssertTrue(scene.pointOfView.camera?.wantsHDR ?? false)
        let sweep = scene.scene.rootNode.childNode(withName: "sweep", recursively: false)
        XCTAssertEqual(sweep?.isHidden, false)
        scene.apply(input(transparent: true), animated: false)
        XCTAssertEqual(sweep?.isHidden, true)
        XCTAssertFalse(scene.pointOfView.camera?.wantsHDR ?? true)
        scene.apply(input(transparent: false), animated: false)
        XCTAssertEqual(sweep?.isHidden, false)
        XCTAssertTrue(scene.pointOfView.camera?.wantsHDR ?? false)
    }

    func testFramingFitsPointsInsideMargin() {
        let points = TurntableFraming.rigPoints()
        for aspect in [4.0 / 3.0, 1.5, 1.6, 21.0 / 9.0] {
            let fit = TurntableFraming.fit(
                points: points, azimuth: 0.4, elevation: 0.4, verticalFOV: 0.45, aspect: aspect, margin: 0.06)
            XCTAssertGreaterThan(fit.distance, 0.5)
            XCTAssertLessThan(fit.distance, 12)
        }
    }

    func testSceneBuildIsQuick() {
        _ = TurntableScene()
        let started = Date()
        _ = TurntableScene()
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
    }
}
