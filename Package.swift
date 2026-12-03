// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Swoop",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SwoopCore", targets: ["SwoopCore"]),
        .executable(name: "swoop", targets: ["SwoopCLI"]),
        .executable(name: "SwoopApp", targets: ["SwoopApp"]),
    ],
    targets: [
        .target(
            name: "SwoopCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // Script-style top-level code; the library itself is checked in strict Swift 6 mode.
        .executableTarget(
            name: "SwoopCLI", dependencies: ["SwoopCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(name: "SwoopApp", dependencies: ["SwoopCore"]),
        .testTarget(name: "SwoopCoreTests", dependencies: ["SwoopCore"]),
    ]
)
