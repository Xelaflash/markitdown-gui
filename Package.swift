// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MarkItDownGUI",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MarkItDownGUI",
            path: "Sources/MarkItDownGUI"
        ),
        .testTarget(
            name: "MarkItDownGUITests",
            dependencies: ["MarkItDownGUI"],
            path: "Tests/MarkItDownGUITests"
        ),
    ]
)
