// PACKAGE: listening-room. Small procedural mesh helpers (lathe, grid, leaf, curtain, record spines).
import AppKit
import SceneKit

/// Accumulates triangles and turns them into one `SCNGeometry`.
struct ListeningRoomMesh {
    var positions: [SCNVector3] = []
    var normals: [SCNVector3] = []
    var uvs: [CGPoint] = []
    var indices: [Int32] = []

    var geometry: SCNGeometry {
        let elements = [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        return SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: positions),
                SCNGeometrySource(normals: normals),
                SCNGeometrySource(textureCoordinates: uvs),
            ], elements: elements)
    }

    /// Adds a (columns+1) x (rows+1) grid. `point(s, t)` with s, t in 0...1; normals come from
    /// finite differences so any smooth surface works. `flip` reverses the winding.
    mutating func addGrid(
        columns: Int, rows: Int, flip: Bool = false, uvRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        point: (Double, Double) -> SIMD3<Double>
    ) {
        let base = Int32(positions.count)
        let eps = 0.002
        for row in 0...rows {
            for column in 0...columns {
                let s = Double(column) / Double(columns)
                let t = Double(row) / Double(rows)
                let p = point(s, t)
                let ds = point(min(1, s + eps), t) - point(max(0, s - eps), t)
                let dt = point(s, min(1, t + eps)) - point(s, max(0, t - eps))
                var n = simd_cross(ds, dt)
                let length = simd_length(n)
                n = length > 1e-12 ? n / length : SIMD3<Double>(0, 1, 0)
                if flip { n = -n }
                positions.append(SCNVector3(p.x, p.y, p.z))
                normals.append(SCNVector3(n.x, n.y, n.z))
                uvs.append(
                    CGPoint(
                        x: uvRect.minX + uvRect.width * s, y: uvRect.minY + uvRect.height * (1 - t)))
            }
        }
        let stride = Int32(columns + 1)
        for row in 0..<rows {
            for column in 0..<columns {
                let a = base + Int32(row) * stride + Int32(column)
                let b = a + 1
                let c = a + stride
                let d = c + 1
                if flip {
                    indices += [a, c, b, b, c, d]
                } else {
                    indices += [a, b, c, b, d, c]
                }
            }
        }
    }

    /// Adds an axis aligned box with the whole `uvRect` on every face.
    mutating func addBox(center: SIMD3<Double>, size: SIMD3<Double>, uvRect: CGRect) {
        let h = size / 2
        // Each face: normal, u axis, v axis (u x v = normal, so the winding faces outward).
        let faces: [[SIMD3<Double>]] = [
            [SIMD3(0, 0, 1), SIMD3(1, 0, 0), SIMD3(0, 1, 0)],
            [SIMD3(0, 0, -1), SIMD3(-1, 0, 0), SIMD3(0, 1, 0)],
            [SIMD3(1, 0, 0), SIMD3(0, 0, -1), SIMD3(0, 1, 0)],
            [SIMD3(-1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 0)],
            [SIMD3(0, 1, 0), SIMD3(1, 0, 0), SIMD3(0, 0, -1)],
            [SIMD3(0, -1, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)],
        ]
        let corners: [(Double, Double)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
        for face in faces {
            let normal = face[0]
            let uAxis = face[1]
            let vAxis = face[2]
            let base = Int32(positions.count)
            let n = SCNVector3(normal.x, normal.y, normal.z)
            let nOffset: SIMD3<Double> = normal * Self.extent(normal, h)
            let uOffset: SIMD3<Double> = uAxis * Self.extent(uAxis, h)
            let vOffset: SIMD3<Double> = vAxis * Self.extent(vAxis, h)
            for (cu, cv) in corners {
                var p: SIMD3<Double> = center + nOffset
                p += uOffset * cu
                p += vOffset * cv
                positions.append(SCNVector3(p.x, p.y, p.z))
                normals.append(n)
                let uu: Double = uvRect.minX + uvRect.width * (cu + 1) / 2
                let vv: Double = uvRect.minY + uvRect.height * (1 - (cv + 1) / 2)
                uvs.append(CGPoint(x: uu, y: vv))
            }
            indices += [base, base + 1, base + 2, base + 1, base + 3, base + 2]
        }
    }

    private static func extent(_ axis: SIMD3<Double>, _ half: SIMD3<Double>) -> Double {
        Swift.abs(axis.x) * half.x + Swift.abs(axis.y) * half.y + Swift.abs(axis.z) * half.z
    }
}

enum ListeningRoomGeometry {
    /// Surface of revolution about +Y. `profile` runs bottom to top as (radius, y).
    static func lathe(profile: [(r: Double, y: Double)], segments: Int = 40, flip: Bool = false) -> SCNGeometry {
        var mesh = ListeningRoomMesh()
        var lengths: [Double] = [0]
        for index in 1..<profile.count {
            let dr = profile[index].r - profile[index - 1].r
            let dy = profile[index].y - profile[index - 1].y
            lengths.append(lengths[index - 1] + (dr * dr + dy * dy).squareRoot())
        }
        let total = max(lengths.last ?? 1, 1e-6)
        func tangent(_ i: Int) -> (Double, Double) {
            let a = profile[max(0, i - 1)]
            let b = profile[min(profile.count - 1, i + 1)]
            let dr = b.r - a.r
            let dy = b.y - a.y
            let length = max((dr * dr + dy * dy).squareRoot(), 1e-9)
            return (dr / length, dy / length)
        }
        for (i, p) in profile.enumerated() {
            let (tr, ty) = tangent(i)
            for j in 0...segments {
                let angle = Double(j) / Double(segments) * 2 * Double.pi
                let c = cos(angle)
                let s = sin(angle)
                var nr = ty
                var ny = -tr
                if flip {
                    nr = -nr
                    ny = -ny
                }
                mesh.positions.append(SCNVector3(p.r * c, p.y, p.r * s))
                mesh.normals.append(SCNVector3(nr * c, ny, nr * s))
                mesh.uvs.append(CGPoint(x: Double(j) / Double(segments), y: 1 - lengths[i] / total))
            }
        }
        let stride = Int32(segments + 1)
        for i in 0..<(profile.count - 1) {
            for j in 0..<segments {
                let a = Int32(i) * stride + Int32(j)
                let b = a + 1
                let c = a + stride
                let d = c + 1
                if flip {
                    mesh.indices += [a, b, c, b, d, c]
                } else {
                    mesh.indices += [a, c, b, b, c, d]
                }
            }
        }
        return mesh.geometry
    }

    /// One smooth, slightly folded, drooping oval leaf. The leaf starts at the origin, points along
    /// +Z (its length), the blade faces +Y. Transform it with `place` into the plant.
    static func addLeaf(
        to mesh: inout ListeningRoomMesh, origin: SIMD3<Double>, yaw: Double, pitch: Double, length: Double,
        width: Double, droop: Double, fold: Double, uvRect: CGRect
    ) {
        let cy = cos(yaw)
        let sy = sin(yaw)
        let cp = cos(pitch)
        let sp = sin(pitch)
        mesh.addGrid(columns: 4, rows: 7, flip: true, uvRect: uvRect) { u, v in
            // u across (0...1 -> -1...1), v along the leaf.
            let across = (u - 0.5) * 2
            let w = width * pow(sin(Double.pi * pow(v, 0.78)), 0.85) * 0.5
            var local = SIMD3<Double>(across * w, 0, v * length)
            local.y += fold * abs(across) * w - droop * v * v * length
            // pitch about X (raise the tip), then yaw about Y.
            let y1 = local.y * cp + local.z * sp
            let z1 = -local.y * sp + local.z * cp
            let x2 = local.x * cy + z1 * sy
            let z2 = -local.x * sy + z1 * cy
            return origin + SIMD3(x2, y1, z2)
        }
    }

    /// A sheer curtain: a pleated sheet hanging from y = top down to y = bottom.
    static func curtain(width: Double, height: Double, pleats: Double, depth: Double, gather: Double) -> SCNGeometry {
        var mesh = ListeningRoomMesh()
        mesh.addGrid(columns: 72, rows: 6, flip: true) { s, t in
            let x = (s - 0.5) * width * gather
            let z = depth * sin(s * pleats * 2 * Double.pi) * (0.55 + 0.45 * t)
            return SIMD3(x, -t * height, z)
        }
        return mesh.geometry
    }
}
