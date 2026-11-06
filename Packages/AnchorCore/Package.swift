// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AnchorCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AnchorCore", targets: ["AnchorCore"])
    ],
    targets: [
        .target(name: "AnchorCore"),
        .testTarget(name: "AnchorCoreTests", dependencies: ["AnchorCore"])
    ]
)
