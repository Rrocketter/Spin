// PACKAGE: turntable. Pure camera-fitting maths for the studio and transparent modes.
import Foundation
import simd

enum TurntableFraming {
    /// Corner points of everything the rig can show: the deck, the sleeve on its
    /// easel and a full stack of five. Fixed, so the camera never moves when the
    /// number of recents changes.
    static func rigPoints() -> [SIMD3<Double>] {
        var points: [SIMD3<Double>] = []
        func box(_ center: SIMD3<Double>, _ half: SIMD3<Double>, yaw: Double = 0, lean: Double = 0, around: SIMD3<Double>? = nil) {
            for sx in [-1.0, 1.0] { for sy in [-1.0, 1.0] { for sz in [-1.0, 1.0] {
                points.append(center + SIMD3(sx, sy, sz) * half)
            } } }
        }
        // Deck (plinth, platter, tonearm).
        box(SIMD3(0, 0.0675, 0), SIMD3(0.235, 0.0675, 0.19))
        // Sleeve: lean about X through its centre, then turn about Y.
        let c = RigMetrics.sleeveCenter
        let half = Double(RigMetrics.sleeveSide) / 2 + 0.008  // easel ledge and shadow stick out a little
        let lean = Double(TurntableSleeveStand.lean), turn = Double(TurntableSleeveStand.turn)
        for sx in [-1.0, 1.0] { for sy in [-1.0, 1.0] {
            let y = sy * half
            let local = SIMD3(sx * half, y * cos(lean), y * sin(lean))
            let rotated = SIMD3(local.x * cos(turn) + local.z * sin(turn), local.y, -local.x * sin(turn) + local.z * cos(turn))
            points.append(SIMD3(Double(c.x), Double(c.y), Double(c.z)) + rotated)
        } }
        // Stack of five.
        for index in 0..<TurntableRecentsStack.maxCount {
            let placed = TurntableRecentsStack.layout(index: index, count: TurntableRecentsStack.maxCount)
            let angle = Double(placed.angle)
            let origin = SIMD3(Double(RigMetrics.stackCenter.x + placed.position.x), Double(placed.position.y), Double(RigMetrics.stackCenter.z + placed.position.z))
            for sx in [-1.0, 1.0] { for sz in [-1.0, 1.0] {
                let x = sx * half, z = sz * half
                points.append(origin + SIMD3(x * cos(angle) + z * sin(angle), 0.002, -x * sin(angle) + z * cos(angle)))
            } }
        }
        return points
    }

    struct Fit {
        var target: SIMD3<Double>
        var distance: Double
    }

    /// Direction from the target back to the camera.
    static func backVector(azimuth: Double, elevation: Double) -> SIMD3<Double> {
        SIMD3(cos(elevation) * sin(azimuth), sin(elevation), cos(elevation) * cos(azimuth))
    }

    /// Smallest distance, and the target that centres the box, so that the box
    /// leaves `margin` (a fraction of the frame) free on each side in both directions.
    static func fit(
        points corners: [SIMD3<Double>], azimuth: Double, elevation: Double,
        verticalFOV: Double, aspect: Double, margin: Double
    ) -> Fit {
        var lower = SIMD3<Double>(repeating: .infinity)
        var upper = SIMD3<Double>(repeating: -.infinity)
        for corner in corners { lower = simd_min(lower, corner); upper = simd_max(upper, corner) }
        let back = backVector(azimuth: azimuth, elevation: elevation)
        let right = simd_normalize(simd_cross(SIMD3(0, 1, 0), back))
        let up = simd_cross(back, right)
        let tanV = tan(verticalFOV / 2)
        let tanH = tanV * aspect
        let limit = 1 - 2 * margin   // margin is a fraction of the frame width / height
        var target = (lower + upper) / 2
        var distance = 2.0

        func extents(target: SIMD3<Double>, distance: Double) -> (minX: Double, maxX: Double, minY: Double, maxY: Double)? {
            let position = target + back * distance
            var result = (minX: Double.infinity, maxX: -Double.infinity, minY: Double.infinity, maxY: -Double.infinity)
            for corner in corners {
                let v = corner - position
                let depth = -simd_dot(v, back)
                guard depth > 0.01 else { return nil }
                let nx = simd_dot(v, right) / (depth * tanH)
                let ny = simd_dot(v, up) / (depth * tanV)
                result.minX = min(result.minX, nx); result.maxX = max(result.maxX, nx)
                result.minY = min(result.minY, ny); result.maxY = max(result.maxY, ny)
            }
            return result
        }

        for _ in 0..<8 {
            var low = 0.2, high = 40.0
            for _ in 0..<40 {
                let mid = (low + high) / 2
                if let e = extents(target: target, distance: mid),
                    max(abs(e.minX), abs(e.maxX), abs(e.minY), abs(e.maxY)) <= limit
                { high = mid } else { low = mid }
            }
            distance = high
            if let e = extents(target: target, distance: distance) {
                target += right * ((e.minX + e.maxX) / 2 * tanH * distance)
                target += up * ((e.minY + e.maxY) / 2 * tanV * distance)
            }
        }
        return Fit(target: target, distance: distance)
    }
}
