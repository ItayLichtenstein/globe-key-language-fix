// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GlobeKeyLanguageFix",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GlobeMeterCore"),
        .executableTarget(name: "GlobeMeter", dependencies: ["GlobeMeterCore"]),
        .executableTarget(name: "FnFix", dependencies: ["GlobeMeterCore"]),
        // Developer tool: types by itself on a deliberately slowed Mac. Not shipped.
        .executableTarget(name: "FnFixLoadTest"),
        .testTarget(name: "GlobeMeterCoreTests", dependencies: ["GlobeMeterCore"]),
    ]
)
