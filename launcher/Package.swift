// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Medium",
    defaultLocalization: "de",
    platforms: [.macOS(.v26)],
    // Crash reports (Services/CrashReports.swift). Set SENTRY_BUILD_XCFRAMEWORK=1 before swift build or swift test, as ci/build-app.sh does: then
    // Sentry's kit is built from its source. Without it SwiftPM downloads 670 MB of ready-made packages first.
    dependencies: [.package(url: "https://github.com/getsentry/sentry-cocoa.git", exact: "9.38.0")],
    targets: [
        .executableTarget(
            name: "Medium",
            dependencies: [.product(name: "Sentry", package: "sentry-cocoa")],
            path: "Sources/Medium"
        ),
        .testTarget(
            name: "MediumTests",
            dependencies: ["Medium"],
            path: "Tests/MediumTests"
        ),
    ]
)
