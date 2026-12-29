// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QSAdjust",
    platforms: [.iOS(.v15)],
    products: [.library(name: "QSAdjust", targets: ["QSAdjust"])],
    dependencies: [
        .package(url: "https://github.com/adjust/ios_sdk.git", exact: "5.8.0"),
        .package(url: "https://github.com/FallPine-iOS/QSAsaAttributionInfo-SPM.git", from: "1.0.1"),
        .package(url: "https://github.com/FallPine-iOS/QSDeviceInfo-SPM.git", from: "1.0.3"),
        .package(url: "https://github.com/FallPine-iOS/QSSharedPreferences-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSAesEncrypt-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSNetRequest-SPM.git", from: "1.0.0"),
        .package(url: "https://github.com/FallPine-iOS/QSLog-SPM.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "QSAdjust",
            dependencies: [
                .product(name: "AdjustSdk", package: "ios_sdk"),
                .product(name: "AdjustGoogleOdm", package: "ios_sdk"),
                .product(name: "QSAsaAttributionInfo", package: "QSAsaAttributionInfo-SPM"),
                .product(name: "QSDeviceInfo", package: "QSDeviceInfo-SPM"),
                .product(name: "QSSharedPreferences", package: "QSSharedPreferences-SPM"),
                .product(name: "QSAesEncrypt", package: "QSAesEncrypt-SPM"),
                .product(name: "QSNetRequest", package: "QSNetRequest-SPM"),
                .product(name: "QSLog", package: "QSLog-SPM")
            ],
            resources: [.process("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(name: "QSAdjustTests", dependencies: ["QSAdjust"])
    ]
)
