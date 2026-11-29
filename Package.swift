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
        // Shared by every platform: settings, themes, analysis, effects, and what each frame shows (DeckScene).
        // Imports only Foundation. A test enforces it, because the Windows app builds this module too.
        .target(name: "NeonCore"),

        // macOS only. Each has a Windows counterpart to write: NeonAudioWindows (WASAPI process loopback)
        // and NeonRenderD3D (Direct3D, drawing DeckScene's items the same way).
        // Core Audio process taps. CoreAudio types stay inside this module.
        .target(name: "NeonAudioMac", dependencies: ["NeonCore"]),
        // Metal drawing of DeckScene's items. Decides nothing about what is shown.
        .target(name: "NeonRenderMetal", dependencies: ["NeonCore"]),
        // The Mac app: window, menu bar item, and settings storage.
        .executableTarget(name: "NeonDeck", dependencies: ["NeonCore", "NeonAudioMac", "NeonRenderMetal"]),
        .executableTarget(name: "NeonProbe", dependencies: ["NeonAudioMac", "NeonCore"]),

        .executableTarget(
            name: "NeonCoreTests", dependencies: ["NeonCore"], path: "Tests/NeonCoreTests",
            swiftSettings: testingSwift, linkerSettings: testingLink),
    ]
)
