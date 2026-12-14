// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSAsaAttributionInfo",
    platforms: [.iOS(.v15), .macOS(.v12), .visionOS(.v1)],
    products: [
        .library(name: "QSAsaAttributionInfo", targets: ["QSAsaAttributionInfo"])
    ],
    targets: [
        .target(name: "QSAsaAttributionInfo"),
        .testTarget(name: "QSAsaAttributionInfoTests", dependencies: ["QSAsaAttributionInfo"])
    ]
)
