// swift-tools-version:6.2
import PackageDescription

/// `theseus-level`: the command-line level tool (`docs/engineering/level-tool.md`).
/// A thin executable over the `LevelTool` engine module; run it through
/// `bin/theseus-level`, which builds it first.
let package = Package(
    name: "LevelToolCLI",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(name: "Modules", path: "../../Modules"),
    ],
    targets: [
        .executableTarget(
            name: "theseus-level",
            dependencies: [.product(name: "LevelTool", package: "Modules")],
            path: "Sources",
            swiftSettings: [.treatAllWarnings(as: .error)],
        ),
    ],
)
