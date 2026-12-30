// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Runtimes",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Runtimes", targets: ["Runtimes"]),
        .executable(name: "towers-cli", targets: ["towers-cli"]),
    ],
    dependencies: [
        .package(path: "../CourseKit"),
    ],
    targets: [
        .target(
            name: "Runtimes",
            // Probe and the check functions are compiled for the iOS simulator at run time,
            // so they travel as source files, not as part of this macOS module.
            resources: [.copy("LessonSupport")]
        ),
        .executableTarget(
            name: "towers-cli",
            dependencies: ["Runtimes", .product(name: "CourseKit", package: "CourseKit")]
        ),
        .testTarget(name: "RuntimesTests", dependencies: ["Runtimes"]),
    ],
    swiftLanguageModes: [.v6]
)
