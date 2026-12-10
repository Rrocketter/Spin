// PACKAGE: turntable. Small geometry and node helpers shared by the turntable files.
import AppKit
import SceneKit
import simd

enum TurntableKit {
    static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    @discardableResult
    static func add(
        _ geometry: SCNGeometry, _ material: SCNMaterial, to parent: SCNNode, name: String? = nil,
        at position: SCNVector3 = SCNVector3Zero
    ) -> SCNNode {
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.name = name
        node.position = position
        parent.addChildNode(node)
        return node
    }

    /// A cylinder of `radius` running from `a` to `b`.
    static func rod(
        from a: SIMD3<Float>, to b: SIMD3<Float>, radius: CGFloat, material: SCNMaterial
    ) -> SCNNode {
        let delta = b - a
        let length = simd_length(delta)
        let cylinder = SCNCylinder(radius: radius, height: CGFloat(length))
        cylinder.radialSegmentCount = 16
        cylinder.firstMaterial = material
        let node = SCNNode(geometry: cylinder)
        let mid = (a + b) / 2
        node.simdPosition = mid
        node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: delta / max(length, 1e-6))
        return node
    }

    /// Indexed triangle mesh. The winding of every triangle is corrected to agree
    /// with its vertex normals, so callers do not need to care about it.
    static func mesh(
        positions: [SIMD3<Float>], normals: [SIMD3<Float>], uvs: [SIMD2<Float>], indices: [UInt32]
    ) -> SCNGeometry {
        var fixed = indices
        var t = 0
        while t + 2 < fixed.count {
            let a = Int(fixed[t]), b = Int(fixed[t + 1]), c = Int(fixed[t + 2])
            let face = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            if simd_dot(face, normals[a] + normals[b] + normals[c]) < 0 { fixed.swapAt(t + 1, t + 2) }
            t += 3
        }
        let vertexSource = SCNGeometrySource(
            vertices: positions.map { SCNVector3(CGFloat($0.x), CGFloat($0.y), CGFloat($0.z)) })
        let normalSource = SCNGeometrySource(
            normals: normals.map { SCNVector3(CGFloat($0.x), CGFloat($0.y), CGFloat($0.z)) })
        let uvSource = SCNGeometrySource(textureCoordinates: uvs.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        let element = SCNGeometryElement(indices: fixed, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource, uvSource], elements: [element])
    }

    /// Surface of revolution about +Y. `profile` holds (radius, y) points ordered
    /// clockwise in the (radius, y) plane: over the top from the axis outwards,
    /// down the side, back to the axis along the bottom. Corners sharper than
    /// about 40 degrees stay hard. With `planarRadius` the UVs are a top-down
    /// projection (used for discs that carry a picture).
    static func lathe(profile: [SIMD2<Float>], segments: Int = 72, planarRadius: Float? = nil) -> SCNGeometry {
        let count = profile.count - 1
        var segmentNormals: [SIMD2<Float>] = []
        var cumulative: [Float] = [0]
        for index in 0..<count {
            let d = profile[index + 1] - profile[index]
            let length = max(simd_length(d), 1e-7)
            segmentNormals.append(SIMD2<Float>(-d.y, d.x) / length)
            cumulative.append(cumulative[index] + length)
        }
        let total = max(cumulative.last ?? 1, 1e-6)
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        let smooth: Float = 0.75
        for s in 0..<count {
            let base = UInt32(positions.count)
            for end in 0..<2 {
                let p = profile[s + end]
                var n = segmentNormals[s]
                if end == 0, s > 0, simd_dot(segmentNormals[s - 1], n) > smooth {
                    n = simd_normalize(segmentNormals[s - 1] + n)
                }
                if end == 1, s < count - 1, simd_dot(segmentNormals[s + 1], n) > smooth {
                    n = simd_normalize(n + segmentNormals[s + 1])
                }
                for j in 0...segments {
                    let theta = Float(j) / Float(segments) * 2 * .pi
                    let st = sin(theta), ct = cos(theta)
                    positions.append(SIMD3<Float>(p.x * st, p.y, p.x * ct))
                    normals.append(simd_normalize(SIMD3<Float>(n.x * st, n.y, n.x * ct)))
                    if let radius = planarRadius {
                        uvs.append(SIMD2<Float>(0.5 + p.x * st / (2 * radius), 0.5 + p.x * ct / (2 * radius)))
                    } else {
                        uvs.append(SIMD2<Float>(Float(j) / Float(segments), cumulative[s + end] / total))
                    }
                }
            }
            let stride = UInt32(segments + 1)
            for j in 0..<UInt32(segments) {
                let a = base + j, b = base + j + 1, c = base + stride + j + 1, d = base + stride + j
                indices += [a, b, c, a, c, d]
            }
        }
        return mesh(positions: positions, normals: normals, uvs: uvs, indices: indices)
    }
}
