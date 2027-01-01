// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AgentDust",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DiskCore"),
        .binaryTarget(name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68"),
        .executableTarget(name: "AgentDust", dependencies: ["DiskCore", "Sparkle"], linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]) ]),
        .testTarget(name: "DiskCoreTests", dependencies: ["DiskCore"]),
        .testTarget(name: "AgentDustTests", dependencies: ["AgentDust", "DiskCore"])
    ]
)
