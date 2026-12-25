// swift-tools-version: 5.9
import PackageDescription

// The desktop shell (Sources/Desktop) imports AppKit and WebKit, which exist
// only on Apple platforms. Declaring it unconditionally would break
// `swift build` on Linux and Windows, taking DockCore and the CLI down with it.
// Building the core and CLI everywhere keeps the cross-platform path honest:
// if a change sneaks an Apple-only API into DockCore, a Linux build fails.
var targets: [Target] = [
    .target(name: "DockCore", dependencies: [.product(name: "Yams", package: "Yams")]),
    .executableTarget(name: "skilldock", dependencies: ["DockCore"], path: "Sources/CLI"),
    .testTarget(name: "DockTests", dependencies: ["DockCore"])
]

#if os(macOS)
targets.append(
    .executableTarget(name: "SkillDockMac", dependencies: ["DockCore"], path: "Sources/Desktop")
)
#endif

let package = Package(
    name: "SkillDock",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Yams", path: ".deps/Yams-6.1.0")],
    targets: targets
)
