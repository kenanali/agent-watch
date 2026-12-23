// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AgentWatch",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SaverCore", path: "Sources/SaverCore"),
        .executableTarget(name: "Preview", dependencies: ["SaverCore"], path: "Sources/Preview"),
        .target(name: "LinkCore", dependencies: ["SaverCore"], path: "Sources/LinkCore"),
        .executableTarget(name: "App", dependencies: ["SaverCore", "LinkCore"], path: "Sources/App"),
        .executableTarget(name: "AgentWatchLink", dependencies: ["SaverCore", "LinkCore"], path: "Sources/AgentWatchLink"),
        .testTarget(name: "SaverCoreTests", dependencies: ["SaverCore", "LinkCore"], path: "Tests/SaverCoreTests"),
    ]
)
