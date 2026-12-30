// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CourseKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "CourseKit", targets: ["CourseKit"]),
    ],
    targets: [
        .target(name: "CourseKit"),
        .testTarget(name: "CourseKitTests", dependencies: ["CourseKit"]),
    ],
    swiftLanguageModes: [.v6]
)
