// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Netzwerkmonitor",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MonitorCore"),
        .executableTarget(name: "Netzwerkmonitor", dependencies: ["MonitorCore"]),
        .testTarget(name: "MonitorCoreTests", dependencies: ["MonitorCore", "Netzwerkmonitor"]),
    ]
)
