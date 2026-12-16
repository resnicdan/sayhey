// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Trigger",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TriggerCore"),
        .executableTarget(name: "TriggerApp", dependencies: ["TriggerCore"]),
        .testTarget(name: "TriggerCoreTests", dependencies: ["TriggerCore"]),
    ],
    swiftLanguageModes: [.v5]
)
