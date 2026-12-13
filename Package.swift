// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GlobeKeyLanguageFix",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GlobeMeterCore"),
        .executableTarget(name: "GlobeMeter", dependencies: ["GlobeMeterCore"]),
        .executableTarget(name: "FnSwitcher", dependencies: ["GlobeMeterCore"]),
        .testTarget(name: "GlobeMeterCoreTests", dependencies: ["GlobeMeterCore"]),
    ]
)
