import Foundation

public struct Settings: Hashable, Codable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    /// v1 always has exactly one deck. The array lets several decks arrive later without a format change.
    public var decks: [DeckConfig]

    public static let `default` = Settings(version: currentVersion, decks: [.default])

    public enum ParseError: Error, Equatable {
        case unsupportedVersion(Int)
        case noDecks
    }

    /// The only way stored settings enter the app. Older versions get migrated here.
    public static func parse(_ data: Data) throws -> Settings {
        let settings = try JSONDecoder().decode(Settings.self, from: data)
        guard settings.version == currentVersion else { throw ParseError.unsupportedVersion(settings.version) }
        guard !settings.decks.isEmpty else { throw ParseError.noDecks }
        return settings
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}
