// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSNetRequest",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSNetRequest", targets: ["QSNetRequest"])
    ],
    dependencies: [
        .package(url: "https://github.com/Alamofire/Alamofire.git", from: "5.11.2"),
        .package(url: "https://github.com/FallPine-iOS/QSJSONParser-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSModelConvert-SPM.git", from: "1.0.0")
    ],
    targets: [
        .target(name: "QSNetRequest", dependencies: [
            .product(name: "Alamofire", package: "Alamofire"),
            .product(name: "QSJSONParser", package: "QSJSONParser-SPM"),
            .product(name: "QSModelConvert", package: "QSModelConvert-SPM")
        ]),
        .testTarget(name: "QSNetRequestTests", dependencies: ["QSNetRequest"])
    ]
)
