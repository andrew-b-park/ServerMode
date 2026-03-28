// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ServerMode",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ServerMode",
            path: "Sources/ServerMode"
        )
    ]
)
