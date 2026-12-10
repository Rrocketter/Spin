// PACKAGE: turntable. Studio sweep geometry and lights for `TurntableScene`.
import AppKit
import SceneKit

enum TurntableStudio {
    /// Floor that curves up into a backdrop in one smooth surface, so there is no horizon line.
    static func sweepNode() -> SCNNode {
        // Profile in (z, y): floor, a quarter circle, then wall.
        let curveRadius: Float = 1.1
        let curveStart: Float = -0.85
        var profile: [(z: Float, y: Float, nz: Float, ny: Float)] = [(5.0, 0, 0, 1), (curveStart, 0, 0, 1)]
        let steps = 28
        for i in 1...steps {
            let phi = Float(i) / Float(steps) * (.pi / 2)
            profile.append((curveStart - curveRadius * sin(phi), curveRadius - curveRadius * cos(phi), sin(phi), cos(phi)))
        }
        profile.append((curveStart - curveRadius, 7.0, 1, 0))
        let halfWidth: Float = 7
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        var run: Float = 0
        for (index, p) in profile.enumerated() {
            if index > 0 { run += hypot(p.z - profile[index - 1].z, p.y - profile[index - 1].y) }
            for sx in [-halfWidth, halfWidth] {
                positions.append(SIMD3(sx, p.y, p.z))
                normals.append(SIMD3(0, p.ny, p.nz))
                uvs.append(SIMD2((sx + halfWidth) / (2 * halfWidth), run / 16))
            }
        }
        for i in 0..<(profile.count - 1) {
            let a = UInt32(i * 2), b = a + 1, c = a + 2, d = a + 3
            indices += [a, b, d, a, d, c]
        }
        let geometry = TurntableKit.mesh(positions: positions, normals: normals, uvs: uvs, indices: indices)
        let material = PBR.material(
            "turntable.sweep", albedo: TurntableAssets.paperAlbedo, roughness: 0.88,
            normal: TurntableAssets.paperNormal, normalIntensity: 0.35, tiling: (14, 14))
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.name = "sweep"
        node.castsShadow = false
        return node
    }

    static func keyLight() -> SCNNode {
        let light = SCNLight()
        light.type = .directional
        light.color = TurntableKit.srgb(1.0, 0.97, 0.93)
        light.intensity = 1000
        light.orthographicScale = 1.7
        light.castsShadow = true
        light.shadowRadius = 6
        light.shadowSampleCount = 16
        light.shadowMapSize = CGSize(width: 2048, height: 2048)
        light.shadowColor = NSColor(white: 0, alpha: 0.7)
        light.zNear = 0.5
        light.zFar = 7
        let node = SCNNode()
        node.name = "keyLight"
        node.light = light
        node.position = SCNVector3(-1.5, 2.2, 2.0)
        node.look(at: SCNVector3(0, 0.05, 0))
        return node
    }

    static func rimLight() -> SCNNode {
        let light = SCNLight()
        light.type = .directional
        light.color = TurntableKit.srgb(0.72, 0.84, 1.0)
        light.intensity = 450
        let node = SCNNode()
        node.name = "rimLight"
        node.light = light
        node.position = SCNVector3(1.6, 1.0, -1.8)
        node.look(at: SCNVector3(-0.05, 0.1, 0))
        return node
    }
}

extension TurntableStudio {
    /// A soft rounded-rectangle shadow, black with alpha.
    private static let softShadowImage: CGImage = TextureKit.draw(width: 256, height: 256, opaque: false) { context in
        context.clear(CGRect(x: 0, y: 0, width: 256, height: 256))
        let steps = 40
        for step in 0..<steps {
            let t = CGFloat(step) / CGFloat(steps - 1)          // 0 outer ... 1 inner
            let inset = 26 + (1 - t) * 0 + t * 62
            let rect = CGRect(x: inset, y: inset, width: 256 - 2 * inset, height: 256 - 2 * inset)
            let alpha = 0.075 * (0.25 + 0.75 * t)
            context.setFillColor(NSColor(white: 0, alpha: alpha).cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 20 + 30 * (1 - t), cornerHeight: 20 + 30 * (1 - t), transform: nil))
            context.fillPath()
        }
    }

    private static let softShadow: SCNMaterial = {
        let material = SCNMaterial()
        material.name = "turntable.softShadow"
        material.lightingModel = .constant
        material.diffuse.contents = softShadowImage
        material.writesToDepthBuffer = false
        material.isDoubleSided = false
        return material
    }()

    /// Blurred dark decals on the surface under the turntable, sleeve and stack.
    /// They read as contact shadows in the studio and keep partial alpha in
    /// transparent mode, where the real shadow-only catcher is not used.
    static func contactShadows() -> SCNNode {
        let root = SCNNode()
        root.name = "contactShadows"
        func decal(_ name: String, _ width: CGFloat, _ depth: CGFloat, x: CGFloat, z: CGFloat, yaw: CGFloat = 0, opacity: CGFloat) {
            let plane = SCNPlane(width: width, height: depth)
            plane.firstMaterial = softShadow
            let node = SCNNode(geometry: plane)
            node.eulerAngles = SCNVector3(-CGFloat.pi / 2, yaw, 0)
            node.position = SCNVector3(x, 0.0006, z)
            node.opacity = opacity
            node.name = name
            node.castsShadow = false
            root.addChildNode(node)
        }
        decal("decalDeck", 0.62, 0.52, x: 0, z: 0, opacity: 0.55)
        decal("decalSleeve", 0.52, 0.20, x: RigMetrics.sleeveCenter.x, z: RigMetrics.sleeveCenter.z, yaw: -0.24, opacity: 0.5)
        decal("decalStack", 0.50, 0.50, x: RigMetrics.stackCenter.x, z: RigMetrics.stackCenter.z + 0.01, opacity: 0.5)
        return root
    }
}
