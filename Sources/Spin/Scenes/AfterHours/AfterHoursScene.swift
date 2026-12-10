// PACKAGE: after-hours. The night room (spec 8.5): dark walls, a warm lamp, city glow in the window.
import AppKit
import SceneKit

final class AfterHoursScene: SpinScene {
    let kind: SceneKind = .afterHours
    let scene = SCNScene()
    let pointOfView = SCNNode()

    private let rig = TurntableRig()
    private let camera = SCNCamera()
    private var currentFraming: Framing = .mid
    private var aspect: CGFloat = 1.6
    private static let moveDuration: TimeInterval = 0.8
    private static let moveKey = "afterHours.cameraMove"

    init() {
        scene.background.contents = NSColor(srgbRed: 0.004, green: 0.005, blue: 0.008, alpha: 1)
        scene.lightingEnvironment.contents = AfterHoursMaterials.environment()
        scene.lightingEnvironment.intensity = 0.6

        let room = AfterHoursRoom.build()
        scene.rootNode.addChildNode(room.root)
        scene.rootNode.addChildNode(AfterHoursFurniture.sideboard())
        scene.rootNode.addChildNode(AfterHoursFurniture.lamp())
        scene.rootNode.addChildNode(AfterHoursFurniture.amplifier())
        scene.rootNode.addChildNode(AfterHoursFurniture.decanterAndGlass())
        scene.rootNode.addChildNode(AfterHoursFurniture.picture())
        scene.rootNode.addChildNode(AfterHoursFurniture.records())
        scene.rootNode.addChildNode(AfterHoursLighting.build())

        rig.node.position = SCNVector3(0, AfterHoursLayout.surfaceY, 0)
        scene.rootNode.addChildNode(rig.node)

        configureCamera()
        pointOfView.name = "camera"
        pointOfView.camera = camera
        scene.rootNode.addChildNode(pointOfView)
        jump(to: AfterHoursFraming.pose(for: currentFraming))
    }

    // MARK: SpinScene

    func apply(_ input: SceneInput, animated: Bool) {
        rig.apply(input, animated: animated)
        moveCamera(to: input.framing, animated: animated)
    }

    func viewportDidChange(aspect: CGFloat) {
        guard aspect.isFinite, aspect > 0.2 else { return }
        self.aspect = aspect
        // Only re-fit when no move is running; a running move reads the new aspect itself.
        if pointOfView.action(forKey: Self.moveKey) == nil {
            camera.fieldOfView = Self.fieldOfView(for: AfterHoursFraming.pose(for: currentFraming).fieldOfView, aspect: aspect)
        }
    }

    // MARK: Camera

    private func configureCamera() {
        camera.zNear = 0.05
        camera.zFar = 30
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0.35
        camera.minimumExposure = 0
        camera.maximumExposure = 0
        camera.whitePoint = 2.2
        camera.bloomIntensity = 0.9
        camera.bloomThreshold = 1.35
        camera.bloomBlurRadius = 14
        camera.vignettingIntensity = 0.85
        camera.vignettingPower = 1.2
        camera.grainIntensity = 0.12
        camera.grainScale = 1.0
        camera.contrast = 0.08
        camera.saturation = 1.05
        camera.wantsDepthOfField = true
        camera.focalBlurSampleCount = 12
    }

    /// Vertical field of view that keeps the designed horizontal extent at any aspect.
    static func fieldOfView(for designed: Float, aspect: CGFloat) -> CGFloat {
        let tanV = tan(CGFloat(designed) * .pi / 360)
        let tanH = tanV * 1.6
        let needed = 2 * atan(tanH / aspect) * 180 / .pi
        return max(CGFloat(designed), needed)
    }

    private func moveCamera(to framing: Framing, animated: Bool) {
        let running = pointOfView.action(forKey: Self.moveKey) != nil
        let target = AfterHoursFraming.pose(for: framing)
        if framing == currentFraming {
            // A move to this framing is already running (or done). Do not restart it.
            if running && !animated {
                pointOfView.removeAction(forKey: Self.moveKey)
                jump(to: target)
            }
            return
        }
        currentFraming = framing
        pointOfView.removeAction(forKey: Self.moveKey)
        guard animated else {
            jump(to: target)
            return
        }

        let startPosition = pointOfView.simdPosition
        let startOrientation = pointOfView.simdOrientation
        let startFov = Float(camera.fieldOfView)
        let startFocus = Float(camera.focusDistance)
        let startStop = Float(camera.fStop)
        let duration = Self.moveDuration
        let action = SCNAction.customAction(duration: duration) { [weak self] node, elapsed in
            guard let self else { return }
            let t = min(1, Float(elapsed) / Float(duration))
            let e = t * t * (3 - 2 * t)  // ease in and out
            let fovGoal = Float(Self.fieldOfView(for: target.fieldOfView, aspect: self.aspect))
            node.simdPosition = startPosition + (target.position - startPosition) * e
            node.simdOrientation = simd_slerp(startOrientation, target.orientation, e)
            self.camera.fieldOfView = CGFloat(startFov + (fovGoal - startFov) * e)
            self.camera.focusDistance = CGFloat(startFocus + (target.focusDistance - startFocus) * e)
            self.camera.fStop = CGFloat(startStop + (target.fStop - startStop) * e)
            if t >= 1 { self.jump(to: target) }
        }
        pointOfView.runAction(action, forKey: Self.moveKey)
    }

    private func jump(to pose: AfterHoursPose) {
        pointOfView.simdPosition = pose.position
        pointOfView.simdOrientation = pose.orientation
        camera.fieldOfView = Self.fieldOfView(for: pose.fieldOfView, aspect: aspect)
        camera.focusDistance = CGFloat(pose.focusDistance)
        camera.fStop = CGFloat(pose.fStop)
    }
}
