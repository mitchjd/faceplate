import Foundation
import FaceplateCore

/// UserDefaults is the boundary. Stored bytes go through `Settings.parse`, and anything unreadable falls back to defaults.
enum SettingsStore {
    private static let key = "settings"

    /// Before the rename to Faceplate, the app saved under this bundle id.
    private static let legacyDomain = "local.neondeck.NeonDeck"

    /// The first launch after the rename starts from the old app's settings, and saves them as its own.
    static func load() -> Settings {
        if let data = UserDefaults.standard.data(forKey: key) {
            return (try? Settings.parse(data)) ?? .default
        }
        guard let data = UserDefaults(suiteName: legacyDomain)?.data(forKey: key),
              let settings = try? Settings.parse(data) else { return .default }
        save(settings)
        return settings
    }

    static func save(_ settings: Settings) {
        guard let data = try? settings.encoded() else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
