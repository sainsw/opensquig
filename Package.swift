// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OpenSquig",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "OpenSquigCore", targets: ["OpenSquigCore"]),
    ],
    targets: [
        // Pure Swift DSP + file formats. No Apple-only frameworks, so it builds
        // and tests on Linux too.
        .target(name: "OpenSquigCore"),
        .testTarget(name: "OpenSquigCoreTests", dependencies: ["OpenSquigCore"]),
    ]
)
