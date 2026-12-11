// PACKAGE: turntable. The shared hero model: turntable, now-playing sleeve, recents stack.
import AppKit
import SceneKit

/// The turntable, the now-playing sleeve and the recents stack as one node,
/// laid out exactly as `RigMetrics` says. Shared by all three scenes.
/// No lights, no camera. Main thread only.
final class TurntableRig {
    /// Add this to a scene. Its origin sits on the supporting surface.
    let node = SCNNode()

    private let deck: TurntableDeck
    private let arm: TurntableTonearm
    private let sleeve: TurntableSleeveStand
    private let stack: TurntableRecentsStack

    // What is currently shown, for diffing.
    private var shownArtworkID: String?
    private var hasShownArtwork = false
    private var shownRecentIDs: [String] = []
    private var isSpinning = false
    private var trackedProgress: Double = 0

    private static let spinKey = "turntable.spin"
    private static let armYawKey = "turntable.arm.yaw"
    private static let armPitchKey = "turntable.arm.pitch"
    private static let armTrackKey = "turntable.arm.track"
    private static let pilotKey = "turntable.pilot"

    init() {
        node.name = "rig"
        deck = TurntableDeck.build()
        arm = TurntableTonearm.build()
        sleeve = TurntableSleeveStand.build()
        stack = TurntableRecentsStack.build()
        node.addChildNode(deck.root)
        node.addChildNode(arm.fixed)
        node.addChildNode(arm.yaw)
        node.addChildNode(sleeve.root)
        node.addChildNode(stack.root)
        arm.yaw.eulerAngles.y = TurntableTonearm.restYaw
        arm.pitch.eulerAngles.x = TurntableTonearm.restPitch
    }

    /// Update art, recents, spin and tonearm. Same rules as `SpinScene.apply`.
    /// Ignores `input.framing` and `input.transparent` (those belong to the scene).
    func apply(_ input: SceneInput, animated: Bool) {
        updateArtwork(input.artwork)
        updateRecents(input.recents)
        updateMotion(spinning: input.isSpinning, progress: input.progress, animated: animated)
    }

    // MARK: Pictures

    private func updateArtwork(_ cover: Cover?) {
        let id = cover?.id
        guard !hasShownArtwork || id != shownArtworkID else { return }
        hasShownArtwork = true
        shownArtworkID = id
        sleeve.frontMaterial.diffuse.contents = cover?.image ?? TurntableAssets.plainSleeve
        deck.labelMaterial.diffuse.contents = TurntableAssets.cachedLabelImage(id: id, cover: cover?.image)
    }

    private func updateRecents(_ recents: [Cover]) {
        let shown = Array(recents.prefix(TurntableRecentsStack.maxCount))
        let ids = shown.map(\.id)
        guard ids != shownRecentIDs else { return }
        for (index, cover) in shown.enumerated() where index >= shownRecentIDs.count || shownRecentIDs[index] != cover.id {
            stack.topMaterials[index].diffuse.contents = cover.image
        }
        if ids.count != shownRecentIDs.count { stack.layoutSlots(count: ids.count) }
        shownRecentIDs = ids
    }

    // MARK: Motion

    private func updateMotion(spinning: Bool, progress: Double, animated: Bool) {
        let wasSpinning = isSpinning
        let yawTarget = TurntableTonearm.yaw(forProgress: progress)

        setSpin(spinning, animated: animated)
        setPilot(spinning, animated: animated)

        guard animated else {
            arm.yaw.removeAllActions()
            arm.pitch.removeAllActions()
            arm.yaw.eulerAngles.y = spinning ? yawTarget : TurntableTonearm.restYaw
            arm.pitch.eulerAngles.x = spinning ? TurntableTonearm.playPitch : TurntableTonearm.restPitch
            trackedProgress = progress
            return
        }

        if spinning && !wasSpinning {
            runArm(yaw: yawTarget, endPitch: TurntableTonearm.playPitch, lift: 0.3, swing: 0.9, lower: 0.4)
            trackedProgress = progress
        } else if !spinning && wasSpinning {
            runArm(yaw: TurntableTonearm.restYaw, endPitch: TurntableTonearm.restPitch, lift: 0.3, swing: 0.9, lower: 0.4)
        } else if spinning, arm.yaw.action(forKey: Self.armYawKey) == nil {
            let jump = abs(progress - trackedProgress)
            if jump > 0.06 {
                runArm(yaw: yawTarget, endPitch: TurntableTonearm.playPitch, lift: 0.15, swing: 0.5, lower: 0.15)
                trackedProgress = progress
            } else if jump > 1e-5 {
                let move = SCNAction.rotateTo(x: 0, y: yawTarget, z: 0, duration: 1.0, usesShortestUnitArc: false)
                move.timingMode = .linear
                arm.yaw.runAction(move, forKey: Self.armTrackKey)
                trackedProgress = progress
            }
        }
    }

    /// Lift, swing, lower. The yaw and pitch actions share one timeline.
    private func runArm(yaw: CGFloat, endPitch: CGFloat, lift: TimeInterval, swing: TimeInterval, lower: TimeInterval) {
        arm.yaw.removeAction(forKey: Self.armTrackKey)
        func rotate(x: CGFloat, y: CGFloat, _ duration: TimeInterval) -> SCNAction {
            let action = SCNAction.rotateTo(x: x, y: y, z: 0, duration: duration, usesShortestUnitArc: false)
            action.timingMode = .easeInEaseOut
            return action
        }
        let up = SCNAction.rotateTo(x: TurntableTonearm.liftPitch, y: 0, z: 0, duration: lift, usesShortestUnitArc: false)
        up.timingMode = .easeInEaseOut
        let down = SCNAction.rotateTo(x: endPitch, y: 0, z: 0, duration: lower, usesShortestUnitArc: false)
        down.timingMode = .easeInEaseOut
        arm.pitch.runAction(.sequence([up, .wait(duration: swing), down]), forKey: Self.armPitchKey)
        let move = rotate(x: 0, y: yaw, swing)
        arm.yaw.runAction(.sequence([.wait(duration: lift), move]), forKey: Self.armYawKey)
    }

    private func setSpin(_ spinning: Bool, animated: Bool) {
        guard spinning != isSpinning else { return }
        isSpinning = spinning
        let spin = deck.spin
        spin.removeAction(forKey: Self.spinKey)
        let omega = CGFloat(RigMetrics.platterRadiansPerSecond)
        let steady = SCNAction.repeatForever(.rotateBy(x: 0, y: -2 * .pi, z: 0, duration: Double(2 * .pi / omega)))
        if !animated {
            if spinning { spin.runAction(steady, forKey: Self.spinKey) }
            return
        }
        let base = spin.eulerAngles.y
        if spinning {
            let t: CGFloat = 1.2
            let ramp = SCNAction.customAction(duration: Double(t)) { node, elapsed in
                let u = min(1, elapsed / t)
                node.eulerAngles.y = base - omega * t * (u * u * u - u * u * u * u / 2)
            }
            spin.runAction(.sequence([ramp, steady]), forKey: Self.spinKey)
        } else {
            let t: CGFloat = 1.8
            let ramp = SCNAction.customAction(duration: Double(t)) { node, elapsed in
                let u = min(1, elapsed / t)
                node.eulerAngles.y = base - omega * t * (u - u * u * u + u * u * u * u / 2)
            }
            spin.runAction(ramp, forKey: Self.spinKey)
        }
    }

    private func setPilot(_ on: Bool, animated: Bool) {
        let target = on ? TurntableDeck.pilotOnIntensity : TurntableDeck.pilotOffIntensity
        let material = deck.pilotMaterial
        if !animated {
            deck.pilot.removeAction(forKey: Self.pilotKey)
            material.emission.intensity = target
            return
        }
        guard material.emission.intensity != target else { return }
        let start = material.emission.intensity
        let fade = SCNAction.customAction(duration: 0.4) { _, elapsed in
            material.emission.intensity = start + (target - start) * min(1, elapsed / 0.4)
        }
        deck.pilot.runAction(fade, forKey: Self.pilotKey)
    }
}
