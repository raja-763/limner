// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Limner",
    platforms: [.macOS(.v14)],
    targets: [
        // Talking to Claude: the conversation, the request and the reply.
        .target(name: "LimnerCore"),
        // Menu bar app: shortcut, the VoiceOver item, the window and what it says.
        .target(name: "LimnerKit", dependencies: ["LimnerCore"]),
        .executableTarget(name: "Limner", dependencies: ["LimnerKit"]),
        .testTarget(name: "LimnerTests", dependencies: ["LimnerCore", "LimnerKit"]),
    ]
)
