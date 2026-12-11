// AppleScript sources and the script runner (spec 5.1, 5.2, 5.5, 5.7).
import AppKit
import Foundation

/// The two players Spin can read. Each has its own script text, bundle id and notification.
enum PlayerApp: String, CaseIterable {
    case spotify, appleMusic

    var bundleID: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .appleMusic: return "com.apple.Music"
        }
    }

    /// Posted by the app itself on play, pause and track changes.
    var changeNotification: Notification.Name {
        switch self {
        case .spotify: return Notification.Name("com.spotify.client.PlaybackStateChanged")
        case .appleMusic: return Notification.Name("com.apple.Music.playerInfo")
        }
    }

    var playbackSource: PlaybackSource {
        switch self {
        case .spotify: return .spotify
        case .appleMusic: return .appleMusic
        }
    }

    /// Sends no Apple event, so it can never launch the app (spec 5.1).
    func isRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains {
            $0.isFinishedLaunching && !$0.isTerminated
        }
    }
}

/// A script kind. The text depends on the app (`source(for:)`); both apps return the same
/// list shapes, so one parser reads both. `artwork` is used by Apple Music only.
enum SpotifyScript: CaseIterable {
    case light, full, playPause, next, previous, artwork

    static let bundleID = PlayerApp.spotify.bundleID

    private static func read(trackExpression: String) -> String {
        """
        tell application id "\(bundleID)"
        \twith timeout of 1 second
        \t\tset s to 0
        \t\tif player state is playing then
        \t\t\tset s to 1
        \t\telse if player state is paused then
        \t\t\tset s to 2
        \t\tend if
        \t\tset p to player position
        \t\ttry
        \(trackExpression)
        \t\tend try
        \tend timeout
        end tell
        """
    }

    private static func command(_ verb: String) -> String {
        """
        tell application id "\(bundleID)"
        \twith timeout of 1 second
        \t\t\(verb)
        \tend timeout
        end tell
        """
    }

    /// Music reports `player position` in seconds and durations in seconds (real). The script
    /// converts the duration to milliseconds so the shared parser applies. Everything that
    /// can fail on a stream or an idle player sits in a `try`.
    private static func musicRead(trackExpression: String) -> String {
        let id = PlayerApp.appleMusic.bundleID
        return """
        tell application id "\(id)"
        \twith timeout of 1 second
        \t\tset s to 0
        \t\tif player state is playing then
        \t\t\tset s to 1
        \t\telse if player state is paused then
        \t\t\tset s to 2
        \t\tend if
        \t\tset p to 0
        \t\ttry
        \t\t\tset p to player position
        \t\tend try
        \t\ttry
        \(trackExpression)
        \t\tend try
        \tend timeout
        end tell
        """
    }

    private static func musicCommand(_ verb: String) -> String {
        let id = PlayerApp.appleMusic.bundleID
        return """
        tell application id "\(id)"
        \twith timeout of 1 second
        \t\t\(verb)
        \tend timeout
        end tell
        """
    }

    func source(for app: PlayerApp) -> String {
        app == .spotify ? source : musicSource
    }

    private var musicSource: String {
        let errorTail = """
        \t\ton error errMsg number errNum
        \t\t\tif errNum is -1712 or errNum is -600 or errNum is -609 or errNum is -1743 then error errMsg number errNum
        """
        switch self {
        case .light:
            return Self.musicRead(
                trackExpression: """
                \t\t\treturn {s, p, persistent ID of current track}
                \(errorTail)
                \t\t\treturn {s, p, ""}
                """)
        case .full:
            return Self.musicRead(
                trackExpression: """
                \t\t\tset t to current track
                \t\t\tset d to 0
                \t\t\ttry
                \t\t\t\tset d to ((duration of t) * 1000) as integer
                \t\t\tend try
                \t\t\tset n to ""
                \t\t\ttry
                \t\t\t\tset n to name of t
                \t\t\tend try
                \t\t\tset a to ""
                \t\t\ttry
                \t\t\t\tset a to artist of t
                \t\t\tend try
                \t\t\tset b to ""
                \t\t\ttry
                \t\t\t\tset b to album of t
                \t\t\tend try
                \t\t\treturn {s, p, d, persistent ID of t, n, a, b, ""}
                \(errorTail)
                \t\t\treturn {s, p, 0, "", "", "", "", ""}
                """)
        case .playPause: return Self.musicCommand("playpause")
        case .next: return Self.musicCommand("next track")
        case .previous: return Self.musicCommand("previous track")
        case .artwork:
            let id = PlayerApp.appleMusic.bundleID
            return """
            tell application id "\(id)"
            \twith timeout of 5 seconds
            \t\ttry
            \t\t\tif (count of artworks of current track) is 0 then return ""
            \t\t\treturn raw data of artwork 1 of current track
            \(errorTail)
            \t\t\treturn ""
            \t\tend try
            \tend timeout
            end tell
            """
        }
    }

    var source: String {
        switch self {
        case .light:
            return Self.read(
                trackExpression: """
                \t\t\treturn {s, p, id of current track}
                \t\ton error errMsg number errNum
                \t\t\tif errNum is -1712 or errNum is -600 or errNum is -609 or errNum is -1743 then error errMsg number errNum
                \t\t\treturn {s, p, ""}
                """)
        case .full:
            return Self.read(
                trackExpression: """
                \t\t\tset t to current track
                \t\t\treturn {s, p, duration of t, id of t, name of t, artist of t, album of t, artwork url of t}
                \t\ton error errMsg number errNum
                \t\t\tif errNum is -1712 or errNum is -600 or errNum is -609 or errNum is -1743 then error errMsg number errNum
                \t\t\treturn {s, p, 0, "", "", "", "", ""}
                """)
        case .playPause: return Self.command("playpause")
        case .next: return Self.command("next track")
        case .previous: return Self.command("previous track")
        case .artwork: return "return \"\""
        }
    }
}

struct SpotifyScriptError: Error, Equatable {
    var code: Int
    var message: String

    static let notPermitted = -1743
    static let timeout = -1712
    static let notRunningCodes: Set<Int> = [-600, -609]
}

/// Runs scripts. Injectable so the bridge can be tested without Spotify.
/// When `runsOffMain` is true the bridge calls `run` only from one serial background queue.
/// Otherwise (test fakes) it calls `run` inline on the main thread.
protocol SpotifyScriptRunning: AnyObject {
    var runsOffMain: Bool { get }
    func run(_ script: SpotifyScript) -> Result<NSAppleEventDescriptor, SpotifyScriptError>
}

extension SpotifyScriptRunning {
    var runsOffMain: Bool { false }
}

/// Real runner: one `NSAppleScript` per script, compiled once, run on the bridge's serial queue.
final class SpotifyAppleScriptRunner: SpotifyScriptRunning {
    private var compiled: [Int: NSAppleScript] = [:]
    /// Guards `compiled`: the artwork read runs on its own queue next to the main script queue.
    private let lock = NSLock()
    private let app: PlayerApp

    init(app: PlayerApp = .spotify) { self.app = app }

    var runsOffMain: Bool { true }

    private func script(_ kind: SpotifyScript) -> NSAppleScript? {
        lock.lock()
        defer { lock.unlock() }
        let key = SpotifyScript.allCases.firstIndex(of: kind) ?? 0
        if let existing = compiled[key] { return existing }
        guard let script = NSAppleScript(source: kind.source(for: app)) else { return nil }
        var error: NSDictionary?
        guard script.compileAndReturnError(&error) else { return nil }
        compiled[key] = script
        return script
    }

    func run(_ kind: SpotifyScript) -> Result<NSAppleEventDescriptor, SpotifyScriptError> {
        guard let script = script(kind) else {
            return .failure(SpotifyScriptError(code: -1, message: "script did not compile"))
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = (error["NSAppleScriptErrorNumber"] as? Int) ?? -1
            let message = (error["NSAppleScriptErrorMessage"] as? String) ?? ""
            return .failure(SpotifyScriptError(code: code, message: message))
        }
        return .success(result)
    }

    /// For tests: compile without executing (sends no command to the player).
    static func compiles(_ kind: SpotifyScript, app: PlayerApp = .spotify) -> Bool {
        guard let script = NSAppleScript(source: kind.source(for: app)) else { return false }
        var error: NSDictionary?
        return script.compileAndReturnError(&error)
    }
}

enum SpotifyRunning {
    /// Sends no Apple event, so it can never launch Spotify (spec 5.1).
    static func isRunning() -> Bool { PlayerApp.spotify.isRunning() }
}

enum AppleMusicRunning {
    /// Sends no Apple event, so it can never launch Music (spec 5.1).
    static func isRunning() -> Bool { PlayerApp.appleMusic.isRunning() }
}

/// Stand-in for an app that is switched off in tests: never runs anything.
final class NullScriptRunner: SpotifyScriptRunning {
    func run(_ script: SpotifyScript) -> Result<NSAppleEventDescriptor, SpotifyScriptError> {
        .failure(SpotifyScriptError(code: SpotifyScriptError.notRunningCodes.min() ?? -600, message: "disabled"))
    }
}
