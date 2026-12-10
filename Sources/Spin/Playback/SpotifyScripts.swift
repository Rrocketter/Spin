// PACKAGE: playback. AppleScript sources and the script runner (spec 5.1, 5.2, 5.5).
import AppKit
import Foundation

enum SpotifyScript: CaseIterable {
    case light, full, playPause, next, previous

    static let bundleID = "com.spotify.client"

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

    var runsOffMain: Bool { true }

    private func script(_ kind: SpotifyScript) -> NSAppleScript? {
        let key = SpotifyScript.allCases.firstIndex(of: kind) ?? 0
        if let existing = compiled[key] { return existing }
        guard let script = NSAppleScript(source: kind.source) else { return nil }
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

    /// For tests: compile without executing (sends no command to Spotify).
    static func compiles(_ kind: SpotifyScript) -> Bool {
        guard let script = NSAppleScript(source: kind.source) else { return false }
        var error: NSDictionary?
        return script.compileAndReturnError(&error)
    }
}

enum SpotifyRunning {
    /// Sends no Apple event, so it can never launch Spotify (spec 5.1).
    static func isRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: SpotifyScript.bundleID).contains {
            $0.isFinishedLaunching && !$0.isTerminated
        }
    }
}
