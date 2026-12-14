// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSLog",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSLog", targets: ["QSLog"])
    ],
    targets: [
        .target(name: "QSLog"),
        .testTarget(name: "QSLogTests", dependencies: ["QSLog"])
    ]
)
