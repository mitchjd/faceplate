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

// Shared by every platform: settings, themes, analysis, effects, and what each frame shows (DeckScene).
// Imports only Foundation. A test enforces it, because the Windows app builds this module too.
var targets: [Target] = [.target(name: "NeonCore")]

#if os(Windows)
// Windows has a working `swift test`, so the tests are an ordinary test target there.
targets.append(.testTarget(name: "NeonCoreTests", dependencies: ["NeonCore"], path: "Tests/NeonCoreTests",
                           exclude: ["Runner.swift"]))
#else
targets.append(.executableTarget(
    name: "NeonCoreTests", dependencies: ["NeonCore"], path: "Tests/NeonCoreTests",
    swiftSettings: testingSwift, linkerSettings: testingLink))
#endif

#if os(Windows)
targets += [
    // Win32, Direct3D 11, DirectComposition and WASAPI, in C++ behind a small C interface. COM is far simpler
    // from C++ than through Swift's vtable imports, and dcomp.h is C++ only. It decides nothing about what is shown.
    .target(name: "NeonWin32",
            linkerSettings: ["d3d11", "dxgi", "d3dcompiler", "dcomp", "dwmapi", "ole32", "uuid",
                             "user32", "gdi32", "shell32", "shcore", "advapi32", "mmdevapi", "version", "runtimeobject"].map { .linkedLibrary($0) }),
    // The Windows app: the deck window, tray icon and menu, settings storage, Open at Login.
    // No @MainActor here: the C layer calls back on the main thread from its own message loop.
    .executableTarget(name: "NeonDeckWindows", dependencies: ["NeonCore", "NeonWin32"],
                      swiftSettings: [.swiftLanguageMode(.v5)],
                      linkerSettings: [.unsafeFlags(["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"])]),
]
#else
targets += [
    // Core Audio process taps. CoreAudio types stay inside this module.
    .target(name: "NeonAudioMac", dependencies: ["NeonCore"]),
    // Metal drawing of DeckScene's items. Decides nothing about what is shown.
    .target(name: "NeonRenderMetal", dependencies: ["NeonCore"]),
    // The Mac app: window, menu bar item, and settings storage.
    .executableTarget(name: "NeonDeck", dependencies: ["NeonCore", "NeonAudioMac", "NeonRenderMetal"]),
    .executableTarget(name: "NeonProbe", dependencies: ["NeonAudioMac", "NeonCore"]),
]
#endif

let package = Package(
    name: "NeonDeck",
    platforms: [.macOS(.v15)],
    targets: targets
)
