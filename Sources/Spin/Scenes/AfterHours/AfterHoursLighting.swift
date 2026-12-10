// After Hours: the lamp is the key. City light is fill, well below it.
import AppKit
import SceneKit

enum AfterHoursLighting {
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func node(_ name: String, _ light: SCNLight, at position: SCNVector3) -> SCNNode {
        let node = SCNNode()
        node.name = name
        node.light = light
        node.position = position
        return node
    }

    private static func aim(_ node: SCNNode, at target: SCNVector3) {
        node.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    }

    static func build() -> SCNNode {
        typealias L = AfterHoursLayout
        let root = SCNNode()
        root.name = "lights"
        let bulb = L.lampBulb

        // 1. Key: the lamp, a warm spot with soft shadows, pooled on the turntable.
        let key = SCNLight()
        key.type = .spot
        key.color = NSColor.white
        key.temperature = 2700
        key.intensity = 120
        key.spotInnerAngle = 22
        key.spotOuterAngle = 62
        key.attenuationStartDistance = 0.5
        key.attenuationEndDistance = 4.0
        key.attenuationFalloffExponent = 2
        key.castsShadow = true
        key.shadowMapSize = CGSize(width: 2048, height: 2048)
        key.shadowRadius = 9
        key.shadowSampleCount = 12
        key.shadowColor = NSColor(white: 0, alpha: 0.78)
        key.shadowBias = 0.002
        key.zNear = 0.1
        key.zFar = 5
        let keyNode = node("lampKey", key, at: bulb)
        aim(keyNode, at: L.poolTarget)
        root.addChildNode(keyNode)

        // 2. Lamp bounce: the same warm light leaking through the shade onto the wall and ceiling.
        let wash = SCNLight()
        wash.type = .omni
        wash.color = NSColor.white
        wash.temperature = 2500
        wash.intensity = 40
        wash.attenuationStartDistance = 0.3
        wash.attenuationEndDistance = 3.2
        wash.attenuationFalloffExponent = 2
        root.addChildNode(node("lampWash", wash, at: SCNVector3(bulb.x, bulb.y + 0.05, bulb.z - 0.10)))

        // 3. Window: cool light from the city, a spot through the glass. Slats shade it.
        let city = SCNLight()
        city.type = .spot
        city.color = rgb(0.45, 0.65, 1.0)
        city.intensity = 120
        city.spotInnerAngle = 40
        city.spotOuterAngle = 95
        city.attenuationStartDistance = 1
        city.attenuationEndDistance = 6
        city.attenuationFalloffExponent = 1
        city.castsShadow = true
        city.shadowMapSize = CGSize(width: 1024, height: 1024)
        city.shadowRadius = 6
        city.shadowSampleCount = 8
        city.shadowColor = NSColor(white: 0, alpha: 0.7)
        city.zNear = 0.3
        city.zFar = 8
        let cityNode = node("cityWash", city, at: SCNVector3(-0.95, 1.55, -1.1))
        aim(cityNode, at: SCNVector3(-0.55, 0.15, 0.9))
        root.addChildNode(cityNode)

        // 4. Cool fill from the front so shadow sides never go to black.
        let fill = SCNLight()
        fill.type = .omni
        fill.color = rgb(0.55, 0.68, 1.0)
        fill.intensity = 24
        root.addChildNode(node("coolFill", fill, at: SCNVector3(-0.4, 1.6, 2.2)))

        // 5. Accent: a dim amber glow from the amplifier valves, plus a magenta kick from the street.
        let amp = SCNLight()
        amp.type = .omni
        amp.color = rgb(1.0, 0.45, 0.15)
        amp.intensity = 8
        amp.attenuationStartDistance = 0.05
        amp.attenuationEndDistance = 0.9
        amp.attenuationFalloffExponent = 2
        root.addChildNode(node("ampGlow", amp, at: SCNVector3(L.ampCenter.x, L.surfaceY + 0.12, L.ampCenter.z + 0.02)))

        let magenta = SCNLight()
        magenta.type = .omni
        magenta.color = rgb(1.0, 0.2, 0.55)
        magenta.intensity = 6
        magenta.attenuationStartDistance = 0.5
        magenta.attenuationEndDistance = 3
        magenta.attenuationFalloffExponent = 2
        root.addChildNode(node("streetAccent", magenta, at: SCNVector3(-1.6, 0.9, -0.1)))
        return root
    }
}
