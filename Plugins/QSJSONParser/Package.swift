// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSJSONParser",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSJSONParser", targets: ["QSJSONParser"])
    ],
    targets: [
        .target(name: "QSJSONParser"),
        .testTarget(name: "QSJSONParserTests", dependencies: ["QSJSONParser"])
    ]
)
