// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIMonitor",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AIMonitor",
            path: "Sources/AIMonitor",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
