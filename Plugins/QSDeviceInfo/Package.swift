// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSDeviceInfo",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "QSDeviceInfo", targets: ["QSDeviceInfo"])
    ],
    targets: [
        .target(name: "QSDeviceInfo"),
        .testTarget(name: "QSDeviceInfoTests", dependencies: ["QSDeviceInfo"])
    ]
)
