// swift-tools-version: 5.9

import Foundation
import PackageDescription

// 主仓库联调使用同一份归因源码，独立发布的包通过版本依赖接入。
let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let localASA = directory.appendingPathComponent("QSAsaAttributionInfo/Package.swift")
let asa: Package.Dependency = directory.lastPathComponent == "Plugins" && FileManager.default.fileExists(atPath: localASA.path)
    ? .package(name: "QSAsaAttributionInfo-SPM", path: "../QSAsaAttributionInfo")
    : .package(url: "https://github.com/FallPine-iOS/QSAsaAttributionInfo-SPM.git", from: "1.0.1")

let package = Package(
    name: "QSAttributionReport",
    platforms: [.iOS(.v15), .macOS(.v12), .visionOS(.v1)],
    products: [
        .library(name: "QSAttributionReport", targets: ["QSAttributionReport"])
    ],
    dependencies: [
        asa,
        .package(url: "https://github.com/FallPine-iOS/QSDeviceInfo-SPM.git", from: "1.0.1"),
        .package(url: "https://github.com/FallPine-iOS/QSIpLocation-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSJSONParser-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSAesEncrypt-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSNetRequest-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSLog-SPM.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "QSAttributionReport",
            dependencies: [
                .product(name: "QSAsaAttributionInfo", package: "QSAsaAttributionInfo-SPM"),
                .product(name: "QSDeviceInfo", package: "QSDeviceInfo-SPM"),
                .product(name: "QSIpLocation", package: "QSIpLocation-SPM"),
                .product(name: "QSJSONParser", package: "QSJSONParser-SPM"),
                .product(name: "QSAesEncrypt", package: "QSAesEncrypt-SPM"),
                .product(name: "QSNetRequest", package: "QSNetRequest-SPM"),
                .product(name: "QSLog", package: "QSLog-SPM")
            ],
            resources: [.process("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(
            name: "QSAttributionReportTests",
            dependencies: [
                "QSAttributionReport",
                .product(name: "QSAesEncrypt", package: "QSAesEncrypt-SPM"),
                .product(name: "QSIpLocation", package: "QSIpLocation-SPM"),
                .product(name: "QSJSONParser", package: "QSJSONParser-SPM")
            ]
        )
    ]
)
