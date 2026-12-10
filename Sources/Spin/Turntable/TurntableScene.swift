// PACKAGE: turntable. Studio scene and transparent mode (spec 8.3).
import AppKit
import SceneKit

final class TurntableScene: SpinScene {
    let kind: SceneKind = .turntable
    let scene = SCNScene()
    let pointOfView = SCNNode()

    private let rig = TurntableRig()
    private let sweep = TurntableStudio.sweepNode()
    private let cameraYaw = SCNNode()
    private let cameraPitch = SCNNode()
    private var aspect: CGFloat = 16.0 / 10.0
    private var transparent = false
    private var hasAppliedTransparency = false
    private var stackShadow: SCNNode?

    private static let azimuth = 24.0 * Double.pi / 180
    private static let elevation = 25.0 * Double.pi / 180
    private static let verticalFOV = 26.0
    /// What the camera must show.
    private static let points = TurntableFraming.rigPoints()

    init() {
        scene.rootNode.addChildNode(rig.node)
        scene.rootNode.addChildNode(sweep)
        scene.rootNode.addChildNode(TurntableStudio.contactShadows())
        stackShadow = scene.rootNode.childNode(withName: "decalStack", recursively: true)

        scene.lightingEnvironment.contents = TurntableAssets.environment
        scene.lightingEnvironment.intensity = 0.9
        scene.background.contents = TurntableKit.srgb(0.62, 0.61, 0.59)
        scene.rootNode.addChildNode(TurntableStudio.keyLight())
        scene.rootNode.addChildNode(TurntableStudio.rimLight())

        let camera = SCNCamera()
        camera.zNear = 0.1
        camera.zFar = 40
        camera.fieldOfView = CGFloat(Self.verticalFOV)
        pointOfView.camera = camera
        pointOfView.name = "camera"
        scene.rootNode.addChildNode(cameraYaw)
        cameraYaw.addChildNode(cameraPitch)
        cameraPitch.addChildNode(pointOfView)

        configureCamera(transparent: false)
        frameCamera()
    }

    func viewportDidChange(aspect: CGFloat) {
        guard aspect.isFinite, aspect > 0.2 else { return }
        self.aspect = aspect
        frameCamera()
    }

    func apply(_ input: SceneInput, animated: Bool) {
        if !hasAppliedTransparency || input.transparent != transparent {
            hasAppliedTransparency = true
            setTransparent(input.transparent)
        }
        rig.apply(input, animated: animated)
        stackShadow?.isHidden = input.recents.isEmpty
    }

    // MARK: Modes

    private func setTransparent(_ on: Bool) {
        transparent = on
        sweep.isHidden = on
        scene.background.contents = on ? NSColor.clear : TurntableKit.srgb(0.62, 0.61, 0.59)
        configureCamera(transparent: on)
        frameCamera()
    }

    private func configureCamera(transparent: Bool) {
        guard let camera = pointOfView.camera else { return }
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0
        camera.minimumExposure = 0
        camera.maximumExposure = 0
        camera.wantsDepthOfField = false
        camera.colorGrading.contents = nil
        camera.motionBlurIntensity = 0
        camera.colorFringeIntensity = 0
        camera.contrast = 0
        camera.saturation = 1
        if transparent {
            camera.wantsHDR = false
            camera.bloomIntensity = 0
            camera.vignettingIntensity = 0
            camera.vignettingPower = 0
            camera.grainIntensity = 0
            camera.screenSpaceAmbientOcclusionIntensity = 0
        } else {
            camera.wantsHDR = true
            camera.bloomIntensity = 0.25
            camera.bloomThreshold = 0.9
            camera.bloomBlurRadius = 8
            camera.vignettingIntensity = 0.35
            camera.vignettingPower = 1.2
            camera.grainIntensity = 0.04
            camera.screenSpaceAmbientOcclusionIntensity = 0.8
            camera.screenSpaceAmbientOcclusionRadius = 0.06
            camera.screenSpaceAmbientOcclusionBias = 0.01
            camera.screenSpaceAmbientOcclusionDepthThreshold = 0.05
        }
    }

    private func frameCamera() {
        let fit = TurntableFraming.fit(
            points: Self.points, azimuth: Self.azimuth, elevation: Self.elevation,
            verticalFOV: Self.verticalFOV * .pi / 180, aspect: Double(aspect), margin: transparent ? 0.06 : 0.05)
        cameraYaw.position = SCNVector3(fit.target.x, fit.target.y, fit.target.z)
        cameraYaw.eulerAngles = SCNVector3(0, Self.azimuth, 0)
        cameraPitch.eulerAngles = SCNVector3(-Self.elevation, 0, 0)
        pointOfView.position = SCNVector3(0, 0, fit.distance)
    }
}
