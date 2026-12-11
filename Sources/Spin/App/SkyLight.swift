// Puts a window on a private WindowServer space that is
// drawn above the lock screen (spec §9.7). The space level is 400 (notification centre at
// screen lock) unless the hidden `debug.lockSpaceLevel` default says otherwise.
// Adapted from SkyLightWindow (https://github.com/Lakr233/SkyLightWindow), MIT License.
// Copyright (c) 2025 Lakr Aream. The full notice is in THIRD_PARTY_NOTICES.md.
// Private API: it may break on a future macOS. When a symbol is missing, `shared`
// is nil and the lock screen overlay stays off.
import AppKit

final class SkyLight {
    static let shared: SkyLight? = SkyLight()

    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let addWindows: AddWindows

    private init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
            let main = dlsym(handle, "SLSMainConnectionID"),
            let create = dlsym(handle, "SLSSpaceCreate"),
            let setLevel = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
            let show = dlsym(handle, "SLSShowSpaces"),
            let add = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces")
        else { return nil }
        connection = unsafeBitCast(main, to: MainConnectionID.self)()
        space = unsafeBitCast(create, to: SpaceCreate.self)(connection, 1, 0)
        _ = unsafeBitCast(setLevel, to: SpaceSetAbsoluteLevel.self)(
            connection, space, Int32(truncatingIfNeeded: LockScreenDebug.spaceLevel()))
        _ = unsafeBitCast(show, to: ShowSpaces.self)(connection, [space] as CFArray)
        addWindows = unsafeBitCast(add, to: AddWindows.self)
    }

    /// Moves `window` to the lock screen space. Call once per window.
    func delegate(_ window: NSWindow) {
        _ = addWindows(connection, space, [window.windowNumber] as CFArray, 7)
    }
}
