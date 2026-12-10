// CORE (owned by the architect). Do not edit in a package.
import AppKit
import SceneKit

/// Small factory for physically based materials so all scenes agree on setup.
enum PBR {
    /// - Parameters:
    ///   - albedo: `NSColor` or `CGImage` (sRGB).
    ///   - roughness / metalness: `CGFloat`/`Double` scalar (0...1) or a grayscale `CGImage`.
    ///   - normal: tangent-space normal map `CGImage`, or nil.
    ///   - tiling: texture repeats across the surface in U and V (1 = once).
    static func material(
        _ name: String,
        albedo: Any,
        roughness: Any = 0.5,
        metalness: Any = 0.0,
        normal: CGImage? = nil,
        normalIntensity: CGFloat = 1.0,
        emission: Any? = nil,
        tiling: (u: Float, v: Float) = (1, 1)
    ) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = name
        material.lightingModel = .physicallyBased
        material.diffuse.contents = albedo
        material.roughness.contents = scalarOrImage(roughness)
        material.metalness.contents = scalarOrImage(metalness)
        if let normal {
            material.normal.contents = normal
            material.normal.intensity = normalIntensity
        }
        if let emission { material.emission.contents = emission }

        let transform = SCNMatrix4MakeScale(CGFloat(tiling.u), CGFloat(tiling.v), 1)
        for property in [material.diffuse, material.roughness, material.metalness, material.normal, material.emission] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.mipFilter = .linear
            property.maxAnisotropy = 8
            property.contentsTransform = transform
        }
        return material
    }

    private static func scalarOrImage(_ value: Any) -> Any {
        switch value {
        case let number as Double: return NSNumber(value: number)
        case let number as CGFloat: return NSNumber(value: Double(number))
        case let number as Float: return NSNumber(value: number)
        case let number as Int: return NSNumber(value: number)
        default: return value
        }
    }
}
