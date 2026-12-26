// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EchoMind",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "EchoCore", targets: ["EchoCore"])],
    targets: [
        .target(name: "EchoCore", path: "Core"),
        .testTarget(name: "EchoCoreTests", dependencies: ["EchoCore"], path: "CoreTests")
    ]
)
