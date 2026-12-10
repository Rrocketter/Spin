// After Hours: surface-of-revolution geometry for the lamp base, decanter, glass and knobs.
import AppKit
import SceneKit

enum AfterHoursLathe {
    /// Revolves `profile` (radius, height) around +Y. Points run bottom to top.
    /// A radius of 0 at the ends closes the shape.
    static func geometry(profile: [(r: CGFloat, y: CGFloat)], segments: Int = 40) -> SCNGeometry {
        precondition(profile.count >= 2)
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var indices: [Int32] = []

        var lengths: [CGFloat] = [0]
        for index in 1..<profile.count {
            let dr = profile[index].r - profile[index - 1].r
            let dy = profile[index].y - profile[index - 1].y
            lengths.append(lengths[index - 1] + (dr * dr + dy * dy).squareRoot())
        }
        let total = max(lengths.last ?? 1, 0.0001)

        for index in 0..<profile.count {
            // Tangent of the profile at this point, averaged over neighbours.
            let previous = profile[max(0, index - 1)]
            let next = profile[min(profile.count - 1, index + 1)]
            var tr = next.r - previous.r
            var ty = next.y - previous.y
            let tl = max((tr * tr + ty * ty).squareRoot(), 0.000_001)
            tr /= tl
            ty /= tl
            // Outward normal in the (r, y) plane is the tangent rotated by -90 degrees.
            let nr = ty
            let ny = -tr
            for step in 0...segments {
                let angle = CGFloat(step) / CGFloat(segments) * 2 * .pi
                let c = cos(angle)
                let s = sin(angle)
                vertices.append(SCNVector3(profile[index].r * c, profile[index].y, profile[index].r * s))
                normals.append(SCNVector3(nr * c, ny, nr * s))
                uvs.append(CGPoint(x: CGFloat(step) / CGFloat(segments), y: lengths[index] / total))
            }
        }
        let row = segments + 1
        for index in 0..<(profile.count - 1) {
            for step in 0..<segments {
                let a = Int32(index * row + step)
                let b = a + 1
                let c = a + Int32(row)
                let d = c + 1
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        let geometry = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: vertices),
                SCNGeometrySource(normals: normals),
                SCNGeometrySource(textureCoordinates: uvs),
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        return geometry
    }
}
