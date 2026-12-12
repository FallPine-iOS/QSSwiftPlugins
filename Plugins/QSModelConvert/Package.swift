// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSModelConvert",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSModelConvert", targets: ["QSModelConvert"])
    ],
    dependencies: [
        .package(url: "https://github.com/FallPine-iOS/QSJSONParser-SPM.git", from: "1.0.0")
    ],
    targets: [
        .target(name: "QSModelConvert", dependencies: [
            .product(name: "QSJSONParser", package: "QSJSONParser-SPM")
        ]),
        .testTarget(name: "QSModelConvertTests", dependencies: [
            "QSModelConvert",
            .product(name: "QSJSONParser", package: "QSJSONParser-SPM")
        ])
    ]
)
