// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QSAdManager",
    platforms: [.iOS(.v15)],
    products: [.library(name: "QSAdManager", targets: ["QSAdManager"])],
    dependencies: [
        .package(url: "https://github.com/googleads/swift-package-manager-google-mobile-ads.git", "13.1.0"..<"14.0.0"),
        .package(url: "https://github.com/googleads/swift-package-manager-google-user-messaging-platform.git", "3.0.0"..<"4.0.0")
    ],
    targets: [
        .target(name: "QSAdManager", dependencies: [
            .product(name: "GoogleMobileAds", package: "swift-package-manager-google-mobile-ads"),
            .product(name: "GoogleUserMessagingPlatform", package: "swift-package-manager-google-user-messaging-platform")
        ])
    ]
)
