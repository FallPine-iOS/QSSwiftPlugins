// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSSubscriptionReport",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "QSSubscriptionReport", targets: ["QSSubscriptionReport"])
    ],
    dependencies: [
        .package(url: "https://github.com/FallPine-iOS/QSAsaAttributionInfo-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSDeviceInfo-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSIpLocation-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSJSONParser-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSAesEncrypt-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSNetRequest-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSSharedPreferences-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSLog-SPM.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "QSSubscriptionReport",
            dependencies: [
                .product(name: "QSAsaAttributionInfo", package: "QSAsaAttributionInfo-SPM"),
                .product(name: "QSDeviceInfo", package: "QSDeviceInfo-SPM"),
                .product(name: "QSIpLocation", package: "QSIpLocation-SPM"),
                .product(name: "QSJSONParser", package: "QSJSONParser-SPM"),
                .product(name: "QSSharedPreferences", package: "QSSharedPreferences-SPM"),
                .product(name: "QSAesEncrypt", package: "QSAesEncrypt-SPM"),
                .product(name: "QSNetRequest", package: "QSNetRequest-SPM"),
                .product(name: "QSLog", package: "QSLog-SPM")
            ],
            resources: [.process("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(
            name: "QSSubscriptionReportTests",
            dependencies: [
                "QSSubscriptionReport",
                .product(name: "QSSharedPreferences", package: "QSSharedPreferences-SPM"),
                .product(name: "QSAesEncrypt", package: "QSAesEncrypt-SPM"),
                .product(name: "QSJSONParser", package: "QSJSONParser-SPM")
            ]
        )
    ]
)
