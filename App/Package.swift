// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TokenRings",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "TokenRings",
            path: "Sources/TokenRings"
        )
    ],
    swiftLanguageModes: [.v5]
)
