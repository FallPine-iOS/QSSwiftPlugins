// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSLaunchShowManager",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSLaunchShowManager", targets: ["QSLaunchShowManager"])
    ],
    targets: [
        .target(name: "QSLaunchShowManager"),
        .testTarget(name: "QSLaunchShowManagerTests", dependencies: ["QSLaunchShowManager"])
    ]
)
