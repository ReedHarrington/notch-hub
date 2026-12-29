// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "NotchHub",
    platforms: [.macOS(.v26)],
    products: [.library(name: "MediaBridge", type: .dynamic, targets: ["MediaBridge"])],
    targets: [
        .target(name: "MediaBridge"),
        .target(name: "NotchCore"),
        .executableTarget(name: "NotchHub", dependencies: ["NotchCore"]),
        .executableTarget(name: "ClaudeStatus", dependencies: ["NotchCore"]),
        .executableTarget(name: "Checks", dependencies: ["NotchCore"]),
    ],
    swiftLanguageModes: [.v5]
)
