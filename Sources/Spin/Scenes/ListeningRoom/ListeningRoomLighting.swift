// PACKAGE: listening-room. Sun through the window, skylight fill, and the environment map.
import AppKit
import SceneKit

enum ListeningRoomLighting {
    /// Direction the sunlight travels (from behind and left of the window toward the room).
    static let sunDirection = SIMD3<Double>(0.60, -0.55, 0.58)

    /// Built once per process and shared by every scene build.
    static let environment: CGImage = TextureKit.environment(
        width: 1024,
        zenith: NSColor(srgbRed: 0.80, green: 0.80, blue: 0.80, alpha: 1),
        horizon: NSColor(srgbRed: 0.78, green: 0.72, blue: 0.64, alpha: 1),
        ground: NSColor(srgbRed: 0.46, green: 0.34, blue: 0.23, alpha: 1),
        lights: [
            EnvironmentLight(
                azimuth: -100, elevation: 28, width: 46, height: 50,
                color: NSColor(srgbRed: 1.0, green: 0.99, blue: 0.96, alpha: 1)),
            EnvironmentLight(
                azimuth: -38, elevation: 38, width: 80, height: 40,
                color: NSColor(srgbRed: 0.92, green: 0.94, blue: 0.98, alpha: 1)),
            EnvironmentLight(
                azimuth: 30, elevation: -12, width: 140, height: 30,
                color: NSColor(srgbRed: 0.80, green: 0.62, blue: 0.42, alpha: 1)),
        ])

    static func install(in scene: SCNScene) {
        // Environment: warm interior sky, a bright card where the window is, a softer card for unseen windows.
        scene.lightingEnvironment.contents = environment
        scene.lightingEnvironment.intensity = 1.5
        scene.background.contents = NSColor(srgbRed: 0.78, green: 0.72, blue: 0.64, alpha: 1)

        // Sun: about 5500 K, low and raking; shadows through frame and mullions.
        let sun = SCNLight()
        sun.type = .directional
        sun.temperature = 5500
        sun.intensity = 4600
        sun.castsShadow = true
        sun.shadowMapSize = CGSize(width: 4096, height: 4096)
        sun.shadowRadius = 4.5
        sun.shadowSampleCount = 12
        sun.shadowColor = NSColor(white: 0, alpha: 0.9)
        sun.shadowBias = 2
        sun.automaticallyAdjustsShadowProjection = false
        sun.orthographicScale = 9
        sun.zNear = 1
        sun.zFar = 24
        let sunNode = SCNNode()
        sunNode.name = "sun"
        sunNode.light = sun
        let target = SIMD3<Double>(0.0, 0.4, 1.0)
        let position = target - sunDirection * 10
        sunNode.position = SCNVector3(position.x, position.y, position.z)
        sunNode.look(at: SCNVector3(target.x, target.y, target.z))
        scene.rootNode.addChildNode(sunNode)

        // Skylight from an unseen window at the front left: soft, slightly cool, gives the rig a form.
        let fill = SCNLight()
        fill.type = .spot
        fill.temperature = 5600
        fill.intensity = 100
        fill.spotInnerAngle = 25
        fill.spotOuterAngle = 70
        fill.castsShadow = true
        fill.shadowMapSize = CGSize(width: 2048, height: 2048)
        fill.shadowRadius = 9
        fill.shadowSampleCount = 12
        fill.shadowColor = NSColor(white: 0, alpha: 0.4)
        fill.zNear = 0.5
        fill.zFar = 12
        let fillNode = SCNNode()
        fillNode.name = "skylight"
        fillNode.light = fill
        fillNode.position = SCNVector3(-1.9, 2.3, 2.1)
        fillNode.look(at: SCNVector3(0.1, 0.65, -0.05))
        scene.rootNode.addChildNode(fillNode)
    }
}
