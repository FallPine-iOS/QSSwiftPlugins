// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSSharedPreferences",
    platforms: [
        .iOS(.v15),
        .watchOS(.v8),
        .macOS(.v12),
        .tvOS(.v15),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "QSSharedPreferences", targets: ["QSSharedPreferences"])
    ],
    targets: [
        .target(name: "QSSharedPreferences", resources: [.process("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "QSSharedPreferencesTests", dependencies: ["QSSharedPreferences"])
    ]
)
