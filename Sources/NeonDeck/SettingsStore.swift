import Foundation
import NeonCore

/// UserDefaults is the boundary. Stored bytes go through `Settings.parse`, and anything unreadable falls back to defaults.
enum SettingsStore {
    private static let key = "settings"

    static func load() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: key), let settings = try? Settings.parse(data) else {
            return .default
        }
        return settings
    }

    static func save(_ settings: Settings) {
        guard let data = try? settings.encoded() else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
