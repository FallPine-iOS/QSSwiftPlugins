// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSAesEncrypt",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSAesEncrypt", targets: ["QSAesEncrypt"])
    ],
    targets: [
        .target(name: "QSAesEncrypt"),
        .testTarget(name: "QSAesEncryptTests", dependencies: ["QSAesEncrypt"])
    ]
)
