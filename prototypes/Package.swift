// swift-tools-version:5.9
// Throwaway P0 prototypes: the same 32x20 neon grid drawn two ways, to measure render cost.
import PackageDescription

let package = Package(
    name: "FaceplateProtos",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "CanvasProto"),
        .executableTarget(name: "MetalProto"),
    ]
)
