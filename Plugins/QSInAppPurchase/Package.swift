// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "QSInAppPurchase",
    platforms: [.iOS(.v17), .watchOS(.v10)],
    products: [
        .library(name: "QSInAppPurchase", targets: ["QSInAppPurchase"])
    ],
    targets: [
        .target(name: "QSInAppPurchase", resources: [.process("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "QSInAppPurchaseTests", dependencies: ["QSInAppPurchase"])
    ]
)
