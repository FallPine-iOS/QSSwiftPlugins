// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSIpLocation",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSIpLocation", targets: ["QSIpLocation"])
    ],
    targets: [
        .target(name: "QSIpLocation", resources: [.process("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "QSIpLocationTests", dependencies: ["QSIpLocation"])
    ]
)
