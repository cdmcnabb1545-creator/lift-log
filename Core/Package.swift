// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiftLogCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [.library(name: "LiftLogCore", targets: ["LiftLogCore"])],
    targets: [
        .target(name: "LiftLogCore"),
        // Writes the drawings to SVG so they can be checked without a simulator.
        .executableTarget(name: "preview", dependencies: ["LiftLogCore"]),
        .testTarget(name: "LiftLogCoreTests", dependencies: ["LiftLogCore"]),
    ]
)
