// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacCool",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CSMC", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "MacCoolCore", dependencies: ["CSMC"]),
        .executableTarget(name: "MacCoolHelper", dependencies: ["MacCoolCore"]),
        .executableTarget(name: "MacCool", dependencies: ["MacCoolCore"]),
        .testTarget(name: "MacCoolCoreTests", dependencies: ["MacCoolCore"]),
    ]
)
