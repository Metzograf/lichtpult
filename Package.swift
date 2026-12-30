// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Lysbord",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "LysbordKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Lysbord", dependencies: ["LysbordKit"]),
        .executableTarget(name: "lysbord-bench", dependencies: ["LysbordKit"]),
        .testTarget(name: "LysbordKitTests", dependencies: ["LysbordKit"]),
    ],
    swiftLanguageModes: [.v5]
)
