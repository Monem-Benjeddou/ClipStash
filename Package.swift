// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ClipStash",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ClipStash", path: "Sources/ClipStash"),
        .testTarget(name: "ClipStashTests", dependencies: ["ClipStash"], path: "Tests/ClipStashTests"),
    ]
)
