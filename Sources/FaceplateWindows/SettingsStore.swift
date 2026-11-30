import Foundation
import FaceplateCore

/// Settings live in %APPDATA%\Faceplate\settings.json. Stored bytes go through `Settings.parse`, and anything
/// unreadable falls back to defaults. Window frames here are Windows ones: device-independent pixels, y down.
enum SettingsStore {
    private static func file(in folder: String) -> URL {
        let base = ProcessInfo.processInfo.environment["APPDATA"] ?? NSHomeDirectory()
        return URL(fileURLWithPath: base).appendingPathComponent(folder).appendingPathComponent("settings.json")
    }

    private static var file: URL { file(in: "Faceplate") }

    /// The first launch after the rename starts from the old app's settings, in %APPDATA%\NeonDeck, and saves
    /// them as its own.
    static func load() -> Settings {
        if let data = try? Data(contentsOf: file) { return (try? Settings.parse(data)) ?? .default }
        guard let data = try? Data(contentsOf: file(in: "NeonDeck")), let settings = try? Settings.parse(data) else {
            return .default
        }
        save(settings)
        return settings
    }

    static func save(_ settings: Settings) {
        guard let data = try? settings.encoded() else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
