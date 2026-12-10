// PACKAGE: listening-room. One camera, three framings, moved by SCNAction only.
import AppKit
import SceneKit

struct ListeningRoomPose {
    var position: SIMD3<Double>
    var target: SIMD3<Double>
    /// Vertical field of view in degrees, designed for 16:10.
    var fov: Double
    /// f-stop for depth of field (large = everything sharp).
    var fStop: Double
}

final class ListeningRoomCameraRig {
    static let designAspect = 1.6
    static let moveDuration: TimeInterval = 0.8
    private static let actionKey = "lr.cameraMove"

    let node = SCNNode()
    private let camera = SCNCamera()
    private(set) var framing: Framing
    private var aspect: Double = designAspect
    /// The pose the camera is showing right now (kept up to date while a move runs).
    private var live: ListeningRoomPose

    static func pose(for framing: Framing) -> ListeningRoomPose {
        switch framing {
        case .wide:
            return ListeningRoomPose(
                position: SIMD3(-0.05, 1.45, 3.8), target: SIMD3(-0.05, 0.78, -0.2), fov: 44, fStop: 22)
        case .mid:
            return ListeningRoomPose(
                position: SIMD3(0.0, 1.06, 2.1), target: SIMD3(0.0, 0.8, -0.04), fov: 36, fStop: 22)
        case .close:
            return ListeningRoomPose(
                position: SIMD3(0.52, 1.14, 0.78), target: SIMD3(-0.03, 0.70, -0.04), fov: 32, fStop: 2.0)
        }
    }

    init(framing: Framing) {
        self.framing = framing
        live = ListeningRoomCameraRig.pose(for: framing)
        node.name = "camera"
        camera.zNear = 0.05
        camera.zFar = 30
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = -0.8
        camera.minimumExposure = -1
        camera.maximumExposure = 1
        camera.averageGray = 0.18
        camera.whitePoint = 1.0
        camera.bloomIntensity = 0.3
        camera.bloomThreshold = 1.2
        camera.bloomBlurRadius = 10
        camera.screenSpaceAmbientOcclusionIntensity = 0.9
        camera.screenSpaceAmbientOcclusionRadius = 0.22
        camera.screenSpaceAmbientOcclusionBias = 0.02
        camera.screenSpaceAmbientOcclusionDepthThreshold = 0.1
        camera.screenSpaceAmbientOcclusionNormalThreshold = 0.3
        camera.saturation = 1.06
        camera.contrast = 0.06
        camera.vignettingIntensity = 0.35
        camera.vignettingPower = 0.9
        camera.wantsDepthOfField = false
        camera.focalBlurSampleCount = 12
        node.camera = camera
        show(live)
        camera.wantsDepthOfField = (framing == .close)
    }

    /// Vertical field of view that keeps the design horizontal coverage for narrow viewports.
    private func effectiveFov(_ fov: Double) -> Double {
        guard aspect < ListeningRoomCameraRig.designAspect else { return fov }
        let half = tan(fov * .pi / 360) * ListeningRoomCameraRig.designAspect / aspect
        return min(72, atan(half) * 360 / .pi)
    }

    private func show(_ pose: ListeningRoomPose) {
        live = pose
        node.position = SCNVector3(pose.position.x, pose.position.y, pose.position.z)
        // Built by hand: `look(at:)` depends on the node's previous orientation, and a framing must not.
        let forward = simd_normalize(pose.target - pose.position)
        let right = simd_normalize(simd_cross(forward, SIMD3<Double>(0, 1, 0)))
        let up = simd_cross(right, forward)
        let basis = simd_float3x3(columns: (SIMD3<Float>(right), SIMD3<Float>(up), SIMD3<Float>(-forward)))
        node.simdOrientation = simd_quatf(basis)
        camera.fieldOfView = CGFloat(effectiveFov(pose.fov))
        let distance = simd_length(pose.target - pose.position)
        camera.focusDistance = CGFloat(distance)
        camera.fStop = CGFloat(pose.fStop)
    }

    func viewportDidChange(aspect newAspect: CGFloat) {
        guard newAspect.isFinite, newAspect > 0.2 else { return }
        aspect = Double(newAspect)
        camera.fieldOfView = CGFloat(effectiveFov(live.fov))
    }

    /// Moves to `framing`. Does nothing when already there.
    func move(to newFraming: Framing, animated: Bool) {
        guard newFraming != framing else { return }
        let from = live
        let to = ListeningRoomCameraRig.pose(for: newFraming)
        let oldFraming = framing
        framing = newFraming
        node.removeAction(forKey: ListeningRoomCameraRig.actionKey)
        guard animated else {
            show(to)
            camera.wantsDepthOfField = newFraming == .close
            return
        }
        camera.wantsDepthOfField = oldFraming == .close || newFraming == .close
        let move = SCNAction.customAction(duration: ListeningRoomCameraRig.moveDuration) { [weak self] _, elapsed in
            guard let self else { return }
            let raw = min(1, max(0, Double(elapsed) / ListeningRoomCameraRig.moveDuration))
            let t = raw * raw * (3 - 2 * raw)
            var pose = from
            pose.position = from.position + (to.position - from.position) * t
            pose.target = from.target + (to.target - from.target) * t
            pose.fov = from.fov + (to.fov - from.fov) * t
            // Interpolate the aperture in log space so the blur grows evenly.
            pose.fStop = exp(log(from.fStop) + (log(to.fStop) - log(from.fStop)) * t)
            self.show(pose)
        }
        let finish = SCNAction.run { [weak self] _ in
            guard let self else { return }
            self.show(to)
            self.camera.wantsDepthOfField = newFraming == .close
        }
        node.runAction(SCNAction.sequence([move, finish]), forKey: ListeningRoomCameraRig.actionKey)
    }
}
