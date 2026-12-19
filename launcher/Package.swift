// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Medium",
    defaultLocalization: "de",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Medium",
            path: "Sources/Medium"
        ),
        .testTarget(
            name: "MediumTests",
            dependencies: ["Medium"],
            path: "Tests/MediumTests"
        ),
    ]
)
