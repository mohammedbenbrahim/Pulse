// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PulseMonitor",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PulseMonitor", targets: ["PulseMonitor"])],
    targets: [
        .executableTarget(
            name: "PulseMonitor",
            path: "Sources/PulseMonitor",
            resources: [.process("../../Resources")]
        )
    ]
)
