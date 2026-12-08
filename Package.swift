// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ProfileSmith",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ProfileSmith",
            path: "Sources/ProfileSmith"
        ),
        .testTarget(
            name: "ProfileSmithTests",
            dependencies: ["ProfileSmith"],
            path: "Tests/ProfileSmithTests"
        ),
    ]
)
