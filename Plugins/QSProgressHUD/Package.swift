// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QSProgressHUD",
    platforms: [.iOS(.v15), .macOS(.v12), .watchOS(.v9), .tvOS(.v15), .visionOS(.v1)],
    products: [.library(name: "QSProgressHUD", targets: ["QSProgressHUD"])],
    targets: [
        .target(name: "QSProgressHUD"),
        .testTarget(name: "QSProgressHUDTests", dependencies: ["QSProgressHUD"])
    ]
)
