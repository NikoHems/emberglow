// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Emberglow",
    platforms: [.macOS(.v14)],
    targets: [
        // Display engine, color math and schedule. No UI.
        .target(name: "EmberglowCore"),
        // The menu bar app.
        .executableTarget(name: "Emberglow", dependencies: ["EmberglowCore"]),
        .testTarget(name: "EmberglowCoreTests", dependencies: ["EmberglowCore"]),
    ]
)
