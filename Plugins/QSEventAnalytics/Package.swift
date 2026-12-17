// swift-tools-version: 5.9

import PackageDescription
import Foundation

// 集中开发时复用相邻源码。独立发布的包依赖支持五个平台的 QSDeviceInfo 版本。
let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let localDevice = directory.deletingLastPathComponent().lastPathComponent == "Plugins"
    && FileManager.default.fileExists(atPath: directory.appendingPathComponent("../QSDeviceInfo/Package.swift").path)
let devicePackage: Package.Dependency = localDevice
    ? .package(path: "../QSDeviceInfo")
    : .package(url: "https://github.com/FallPine-iOS/QSDeviceInfo-SPM.git", from: "1.0.3")

let package = Package(
    name: "QSEventAnalytics",
    platforms: [.iOS(.v15), .watchOS(.v8), .macOS(.v12), .tvOS(.v15), .visionOS(.v1)],
    products: [.library(name: "QSEventAnalytics", targets: ["QSEventAnalytics"])],
    dependencies: [
        devicePackage,
        .package(url: "https://github.com/FallPine-iOS/QSNetRequest-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSIpLocation-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSLog-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/firebase/firebase-ios-sdk.git", from: "12.10.0")
    ],
    targets: [
        .target(
            name: "QSEventAnalytics",
            dependencies: [
                .product(name: "QSDeviceInfo", package: localDevice ? "QSDeviceInfo" : "QSDeviceInfo-SPM"),
                .product(name: "QSNetRequest", package: "QSNetRequest-SPM"),
                .product(name: "QSIpLocation", package: "QSIpLocation-SPM"),
                .product(name: "QSLog", package: "QSLog-SPM"),
                .product(name: "FirebaseCore", package: "firebase-ios-sdk", condition: .when(platforms: [.iOS, .macOS, .tvOS])),
                .product(name: "FirebaseAnalyticsCore", package: "firebase-ios-sdk", condition: .when(platforms: [.iOS, .macOS, .tvOS]))
            ],
            resources: [.process("PrivacyInfo.xcprivacy")],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(name: "QSEventAnalyticsTests", dependencies: ["QSEventAnalytics"])
    ]
)
