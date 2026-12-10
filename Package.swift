// swift-tools-version:5.10
// Tools version 5.10 keeps the package in Swift 5 language mode (no strict
// concurrency) even though the installed toolchain is Swift 6.
import PackageDescription

let package = Package(
    name: "Spin",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Spin",
            path: "Sources/Spin"
        ),
        .testTarget(
            name: "SpinTests",
            dependencies: ["Spin"],
            path: "Tests/SpinTests"
        ),
    ]
)
