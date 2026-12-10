// After Hours: the numbers that place everything. Metres, +Y up, +Z toward the viewer.
import AppKit
import SceneKit

enum AfterHoursLayout {
    // Sideboard: a long, low lacquered credenza. The top is 2.40 x 0.56 m.
    static let surfaceY: CGFloat = 0.62
    static let boardWidth: CGFloat = 2.40
    static let boardDepth: CGFloat = 0.56
    static let boardCenterZ: CGFloat = -0.04
    static var boardSurface: CGSize { CGSize(width: boardWidth, height: boardDepth) }

    // Back wall (inner face) and room.
    static let wallZ: CGFloat = -0.34
    static let wallThickness: CGFloat = 0.14
    static let roomHalfWidth: CGFloat = 2.8
    static let ceilingY: CGFloat = 2.7

    // Window: a tall opening in the back wall, left of the rig, sill just above the sideboard top.
    static let windowMinX: CGFloat = -1.70
    static let windowMaxX: CGFloat = -0.20
    static let windowMinY: CGFloat = 0.70
    static let windowMaxY: CGFloat = 2.12
    static var windowCenter: SCNVector3 {
        SCNVector3((windowMinX + windowMaxX) / 2, (windowMinY + windowMaxY) / 2, wallZ)
    }

    // City backdrop outside the glass.
    static let cityZ: CGFloat = -1.8
    static let citySize = CGSize(width: 5.6, height: 3.15)
    static let cityCenter = SCNVector3(-1.05, 1.5, cityZ)

    // Props.
    static let lampBase = SCNVector3(1.0, surfaceY, -0.12)
    static let lampShadeBottom: CGFloat = 0.50   // above the sideboard top
    static let lampBulb = SCNVector3(1.0, surfaceY + 0.63, -0.12)
    static let ampCenter = SCNVector3(-0.98, surfaceY, -0.12)
    static let decanterBase = SCNVector3(0.99, surfaceY, 0.14)
    static let glassBase = SCNVector3(0.84, surfaceY, 0.17)
    static let pictureCenter = SCNVector3(0.18, 1.58, wallZ)
    static let recordsBase = SCNVector3(1.55, 0, -0.16)

    // Where the lamp throws its pool: the record and its surroundings.
    static var poolTarget: SCNVector3 {
        SCNVector3(
            RigMetrics.recordCenter.x - 0.12, surfaceY + 0.04, RigMetrics.recordCenter.z + 0.04)
    }
}

/// A camera pose. Orientation is a quaternion so that a move can interpolate it.
struct AfterHoursPose: Equatable {
    var position: SIMD3<Float>
    var orientation: simd_quatf
    /// Vertical field of view in degrees at the designed 16:10 aspect.
    var fieldOfView: Float
    var focusDistance: Float
    var fStop: Float
    /// Horizontal half-extent we promise to keep at any aspect (for 16:10 equals the design).
    var horizontalFieldOfView: Float {
        let tanV = tanf(fieldOfView * .pi / 360)
        return 2 * atanf(tanV * 1.6) * 180 / .pi
    }

    static func == (lhs: AfterHoursPose, rhs: AfterHoursPose) -> Bool {
        lhs.position == rhs.position && lhs.orientation.vector == rhs.orientation.vector
            && lhs.fieldOfView == rhs.fieldOfView
    }

    static func make(
        position: SCNVector3, target: SCNVector3, fieldOfView: Float, focusDistance: Float, fStop: Float
    ) -> AfterHoursPose {
        let scratch = SCNNode()
        scratch.position = position
        scratch.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        return AfterHoursPose(
            position: SIMD3(Float(position.x), Float(position.y), Float(position.z)),
            orientation: scratch.simdOrientation, fieldOfView: fieldOfView,
            focusDistance: focusDistance, fStop: fStop)
    }
}

enum AfterHoursFraming {
    static func pose(for framing: Framing) -> AfterHoursPose {
        switch framing {
        case .wide:
            return .make(
                position: SCNVector3(0.10, 1.22, 3.30), target: SCNVector3(-0.15, 1.02, -0.30),
                fieldOfView: 40, focusDistance: 3.4, fStop: 4.0)
        case .mid:
            return .make(
                position: SCNVector3(0.0, 1.14, 2.15), target: SCNVector3(0.0, 0.70, 0.0),
                fieldOfView: 33, focusDistance: 2.2, fStop: 5.6)
        case .close:
            return .make(
                position: SCNVector3(0.60, 0.98, 0.78), target: SCNVector3(-0.15, 0.78, -0.05),
                fieldOfView: 34, focusDistance: 1.0, fStop: 1.0)
        }
    }
}
