// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "EazyDesc",
    platforms: [.macOS(.v14)],
    targets: [
        // Talking to Claude: the conversation, the request and the reply.
        .target(name: "EazyDescCore"),
        // Menu bar app: shortcut, the VoiceOver item, the window and what it says.
        .target(name: "EazyDescKit", dependencies: ["EazyDescCore"]),
        .executableTarget(name: "EazyDesc", dependencies: ["EazyDescKit"]),
        .testTarget(name: "EazyDescTests", dependencies: ["EazyDescCore", "EazyDescKit"]),
    ]
)
