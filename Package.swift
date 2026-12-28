// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Lichtpult",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "LichtpultKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Lichtpult", dependencies: ["LichtpultKit"]),
        .executableTarget(name: "lichtpult-werkbank", dependencies: ["LichtpultKit"]),
        .testTarget(name: "LichtpultKitTests", dependencies: ["LichtpultKit"]),
    ],
    swiftLanguageModes: [.v5]
)
