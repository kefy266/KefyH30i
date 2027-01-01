// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SoundcoreH30iControl",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SoundcoreH30iControl",
            path: "Sources/SoundcoreH30iControl"
        )
    ]
)
