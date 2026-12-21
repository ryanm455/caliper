// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Caliper",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Caliper", targets: ["ProtractorApp"]),
        .library(name: "ProtractorCore", targets: ["ProtractorCore"])
    ],
    targets: [
        .target(
            name: "ProtractorCore",
            path: "Sources/ProtractorCore"
        ),
        .executableTarget(
            name: "ProtractorApp",
            dependencies: ["ProtractorCore"],
            path: "Sources/ProtractorApp"
        ),
        .testTarget(
            name: "ProtractorCoreTests",
            dependencies: ["ProtractorCore", "ProtractorApp"],
            path: "Tests/ProtractorCoreTests"
        )
    ]
)
