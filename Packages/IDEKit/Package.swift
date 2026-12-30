// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IDEKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "IDEKit", targets: ["IDEKit"]),
    ],
    targets: [
        .target(name: "IDEKit"),
        .testTarget(name: "IDEKitTests", dependencies: ["IDEKit"]),
    ],
    swiftLanguageModes: [.v6]
)
