// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GitHubScreensaver",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SaverCore", path: "Sources/SaverCore"),
        .executableTarget(name: "Preview", dependencies: ["SaverCore"], path: "Sources/Preview"),
        .executableTarget(name: "GitHubLink", dependencies: ["SaverCore"], path: "Sources/GitHubLink"),
        .testTarget(name: "SaverCoreTests", dependencies: ["SaverCore"], path: "Tests/SaverCoreTests"),
    ]
)
