// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SkillDock",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Yams", path: ".deps/Yams-6.1.0")],
    targets: [
        .target(name: "DockCore", dependencies: [.product(name: "Yams", package: "Yams")]),
        .executableTarget(name: "SkillDockMac", dependencies: ["DockCore"], path: "Sources/Desktop"),
        .executableTarget(name: "skilldock", dependencies: ["DockCore"], path: "Sources/CLI"),
        .testTarget(name: "DockTests", dependencies: ["DockCore"])
    ]
)
