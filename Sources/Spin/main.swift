// CORE (owned by the architect). Do not edit in a package.
//
// Entry point. Top-level code is used instead of `@main` so the headless
// snapshot tool can run before any UI starts. `SpinApp` (Sources/Spin/App) must
// therefore NOT carry the `@main` attribute.
import SwiftUI

if SnapshotTool.runIfRequested(CommandLine.arguments) {
    exit(0)
}

SpinApp.main()
