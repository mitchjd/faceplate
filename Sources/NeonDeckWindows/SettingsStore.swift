import Foundation
import NeonCore

/// Settings live in %APPDATA%\NeonDeck\settings.json. Stored bytes go through `Settings.parse`, and anything
/// unreadable falls back to defaults. Window frames here are Windows ones: device-independent pixels, y down.
enum SettingsStore {
    private static var file: URL {
        let base = ProcessInfo.processInfo.environment["APPDATA"] ?? NSHomeDirectory()
        return URL(fileURLWithPath: base).appendingPathComponent("NeonDeck").appendingPathComponent("settings.json")
    }

    static func load() -> Settings {
        guard let data = try? Data(contentsOf: file), let settings = try? Settings.parse(data) else { return .default }
        return settings
    }

    static func save(_ settings: Settings) {
        guard let data = try? settings.encoded() else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
