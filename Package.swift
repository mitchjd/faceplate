// swift-tools-version:6.0
import PackageDescription

// The Command Line Tools ship swift-testing outside the default search paths, and `swift test` there
// exits 0 without running any test. So the tests build as an executable: run them with
// `swift run NeonCoreTests`. A failing test exits 1.
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let cltLibs = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
let testingSwift: [SwiftSetting] = [.unsafeFlags(["-F", cltFrameworks])]
let testingLink: [LinkerSetting] = [.unsafeFlags([
    "-F", cltFrameworks,
    "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
    "-Xlinker", "-rpath", "-Xlinker", cltLibs,
])]

let package = Package(
    name: "NeonDeck",
    platforms: [.macOS(.v15)],
    targets: [
        // Pure domain code. Imports only Foundation and Accelerate.
        .target(name: "NeonCore"),
        // Core Audio process taps. CoreAudio types stay inside this module.
        .target(name: "NeonAudio", dependencies: ["NeonCore"]),
        .executableTarget(name: "NeonProbe", dependencies: ["NeonAudio", "NeonCore"]),
        // Metal drawing. One renderer per DisplayElement case.
        .target(name: "NeonRender", dependencies: ["NeonCore"]),
        // The app: window, menu bar item, and settings persistence.
        .executableTarget(name: "NeonDeck", dependencies: ["NeonCore", "NeonAudio", "NeonRender"]),
        .executableTarget(
            name: "NeonCoreTests", dependencies: ["NeonCore"], path: "Tests/NeonCoreTests",
            swiftSettings: testingSwift, linkerSettings: testingLink),
    ]
)
