// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Separ",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "SeparCore"),
        .executableTarget(name: "SeparApp", dependencies: ["SeparCore"]),
        .testTarget(name: "SeparCoreTests", dependencies: ["SeparCore"]),
    ]
)
