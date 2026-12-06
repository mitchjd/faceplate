import Foundation

// Updating from GitHub releases. FaceplateCore decides whether a release is newer, which file to fetch, whether
// the download is intact, and what the menu and settings window say. Each platform fetches, unpacks, swaps the
// app in place and relaunches it.

/// A release's version, such as 0.4.0. Tags carry a leading "v".
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    /// Without trailing zeros, so 0.4 and 0.4.0 are the same version.
    public let parts: [Int]

    /// nil for anything that isn't up to four whole numbers, such as "dev" or a pre-release like "0.5.0-beta".
    public init?(_ raw: String) {
        var text = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        let numbers = text.split(separator: ".", omittingEmptySubsequences: false)
            .map { $0.allSatisfy(\.isASCII) ? Int($0) : nil }
        guard (1...4).contains(numbers.count), numbers.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        var parts = numbers.map { $0! }
        while parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    /// Builds made outside a release are 0.0.0, and never update: they'd replace a build being worked on.
    public var isRelease: Bool { !parts.isEmpty }

    public var description: String {
        var shown = parts
        while shown.count < 3 { shown.append(0) }
        return shown.map(String.init).joined(separator: ".")
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}

/// Which file of a release each app installs from.
public enum UpdatePlatform: Sendable {
    case mac, windows

    /// Release files are named like `Faceplate-v0.4.0-mac.zip`.
    public var archiveSuffix: String {
        switch self {
        case .mac: "-mac.zip"
        case .windows: "-windows-x64.zip"
        }
    }
}

/// A newer release, and where its files are.
public struct AvailableUpdate: Hashable, Sendable {
    public let version: AppVersion
    public let archiveName: String
    public let archiveURL: URL
    /// The release's `SHA256SUMS.txt`, which holds the archive's checksum.
    public let checksumsURL: URL
    /// The release's page on GitHub, with its notes.
    public let pageURL: URL?
}

public enum UpdateError: Error, Equatable, CustomStringConvertible {
    case unreadableRelease
    /// The release has no file for this platform, or no checksums file.
    case missingFile(String)
    /// The download doesn't match its checksum: it's incomplete or damaged.
    case checksumMismatch
    /// The unpacked download isn't the app it should be.
    case badArchive(String)
    /// Fetching, unpacking or moving files failed. The platform says why.
    case failed(String)

    public var description: String {
        switch self {
        case .unreadableRelease: "GitHub's answer about the latest release couldn't be read."
        case .missingFile(let name): "The release has no \(name)."
        case .checksumMismatch: "The download was incomplete or damaged. Nothing was changed."
        case .badArchive(let reason): "The download isn't a Faceplate build: \(reason). Nothing was changed."
        case .failed(let reason): reason
        }
    }
}

public enum Updates {
    public static let repository = "mitchjd/faceplate"
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/\(repository)/releases")!
    /// GitHub's API turns away requests without one.
    public static let userAgent = "Faceplate"
    /// Every release publishes this beside its archives, in `sha256sum`'s format.
    public static let checksumsName = "SHA256SUMS.txt"
    /// Automatic checks run at launch and then once a day.
    public static let checkInterval: TimeInterval = 24 * 60 * 60

    /// What GitHub's latest release offers this platform, or nil when it's no newer than `current`.
    /// `data` is the answer from `latestReleaseURL`.
    public static func update(fromLatestRelease data: Data, current: AppVersion,
                              platform: UpdatePlatform) throws -> AvailableUpdate? {
        guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: data),
              let version = AppVersion(release.tag_name) else { throw UpdateError.unreadableRelease }
        guard version > current, release.draft != true, release.prerelease != true else { return nil }
        guard let archive = release.assets.first(where: { $0.name.hasSuffix(platform.archiveSuffix) }) else {
            throw UpdateError.missingFile("file ending in \(platform.archiveSuffix)")
        }
        guard let sums = release.assets.first(where: { $0.name == checksumsName }) else {
            throw UpdateError.missingFile(checksumsName)
        }
        return AvailableUpdate(version: version, archiveName: archive.name, archiveURL: archive.browser_download_url,
                               checksumsURL: sums.browser_download_url, pageURL: release.html_url)
    }

    /// Throws unless `archive` matches its line in the checksums file.
    public static func verify(_ archive: Data, named name: String, checksums: String) throws {
        guard let expected = parseChecksums(checksums)[name] else { throw UpdateError.missingFile("checksum for \(name)") }
        guard SHA256.hex(archive) == expected else { throw UpdateError.checksumMismatch }
    }

    /// `sha256sum`'s lines: the hex digest, a space, then the file name after a space (text) or an asterisk (binary).
    static func parseChecksums(_ text: String) -> [String: String] {
        var sums: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", maxSplits: 1)
            guard fields.count == 2, fields[0].count == 64 else { continue }
            var name = fields[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            sums[name] = fields[0].lowercased()
        }
        return sums
    }

    /// The part of GitHub's release JSON that's used.
    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let html_url: URL?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]
    }
}

// MARK: The update flow

/// Where updating stands, and what the menu, the settings window and the dialogs say about it. Each platform
/// keeps one, does the fetching and installing it asks for, and reports back.
public struct UpdateFlow: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case checking(manual: Bool)
        case upToDate
        case available(AvailableUpdate)
        case installing(AvailableUpdate)
        case failed(String)
    }

    /// nil for a build made outside a release, which never updates.
    public let current: AppVersion?
    public let platform: UpdatePlatform
    public private(set) var state = State.idle
    public private(set) var lastCheck: Date?

    /// `version` is the running app's, such as Info.plist's or the `version.txt` packed beside the exe.
    public init(version: String?, platform: UpdatePlatform) {
        current = version.flatMap(AppVersion.init).flatMap { $0.isRelease ? $0 : nil }
        self.platform = platform
    }

    public var canUpdate: Bool { current != nil }

    private var busy: Bool {
        switch state {
        case .checking, .installing: true
        default: false
        }
    }

    /// Automatic checks, when the setting is on: at launch, then once a day.
    public func isCheckDue(now: Date, automatic: Bool) -> Bool {
        guard canUpdate, automatic, !busy else { return false }
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= Updates.checkInterval
    }

    /// Returns false when a check can't start now. Otherwise fetch `Updates.latestReleaseURL` and call `checkFinished`.
    public mutating func checkStarted(now: Date, manual: Bool) -> Bool {
        guard canUpdate, !busy else { return false }
        known = availableUpdate
        state = .checking(manual: manual)
        lastCheck = now
        return true
    }

    /// What to tell the user after a check they asked for. Automatic checks say nothing: the menu shows the update.
    public enum CheckOutcome: Equatable, Sendable {
        case quiet
        case upToDate(title: String, text: String)
        case available(AvailableUpdate)
        case failed(title: String, text: String)
    }

    /// `result` is the latest release's JSON, or why it couldn't be fetched.
    public mutating func checkFinished(_ result: Result<Data, UpdateError>) -> CheckOutcome {
        guard case .checking(let manual) = state, let current else { return .quiet }
        let update: AvailableUpdate?
        do {
            update = try Updates.update(fromLatestRelease: result.get(), current: current, platform: platform)
        } catch {
            let reason = (error as? UpdateError)?.description ?? "\(error)"
            // A failed automatic check keeps an update it already found.
            if !manual, let known {
                state = .available(known)
                return .quiet
            }
            state = .failed(reason)
            return manual ? .failed(title: "Couldn't check for updates", text: reason) : .quiet
        }
        if let update {
            state = .available(update)
            return manual ? .available(update) : .quiet
        }
        state = .upToDate
        return manual ? .upToDate(title: "Faceplate is up to date",
                                  text: "Version \(current) is the latest release.") : .quiet
    }

    private var known: AvailableUpdate?

    public var availableUpdate: AvailableUpdate? {
        if case .available(let update) = state { update } else { nil }
    }

    /// The dialog before installing. Its buttons are Install and Not Now.
    public static func confirmation(for update: AvailableUpdate) -> (title: String, text: String) {
        ("Faceplate \(update.version) is available",
         "Faceplate will download it, replace itself and restart. Your settings stay as they are.")
    }

    /// Returns the update to fetch, or nil when there's none or one is already installing.
    public mutating func installStarted() -> AvailableUpdate? {
        guard let update = availableUpdate else { return nil }
        state = .installing(update)
        return update
    }

    /// The install stopped before anything changed. The update stays on offer.
    public mutating func installFailed(_ error: UpdateError) -> (title: String, text: String) {
        if case .installing(let update) = state { state = .available(update) }
        return ("Couldn't install the update", error.description)
    }

    // MARK: What the menu and settings window show

    /// The settings window's row title.
    public var versionText: String {
        current.map { "Faceplate \($0)" } ?? "Faceplate (development build)"
    }

    /// The line under it.
    public var statusText: String {
        guard canUpdate else { return "Builds made outside a release don't update." }
        switch state {
        case .idle: return "Not checked yet."
        case .checking: return "Checking for updates…"
        case .upToDate: return "Up to date."
        case .available(let update): return "Version \(update.version) is available."
        case .installing(let update): return "Downloading version \(update.version)…"
        case .failed(let reason): return "The last check failed. \(reason)"
        }
    }

    /// The settings window's button, or nil when there's nothing to press.
    public var actionTitle: String? {
        guard canUpdate else { return nil }
        switch state {
        case .available(let update): return "Install \(update.version)…"
        case .checking, .installing: return nil
        default: return "Check Now"
        }
    }

    /// The menu's line, shown only while there's an update. Disabled while it installs.
    public var trayTitle: (title: String, enabled: Bool)? {
        switch state {
        case .available(let update): ("Install Update \(update.version)…", true)
        case .installing(let update): ("Downloading Update \(update.version)…", false)
        default: nil
        }
    }

    /// What the settings window's button or the menu's line does now.
    public enum Action: Equatable, Sendable { case check, install, none }

    public var action: Action {
        guard canUpdate else { return .none }
        switch state {
        case .available: return .install
        case .checking, .installing: return .none
        default: return .check
        }
    }
}

// MARK: SHA-256

/// SHA-256, for checking downloads. FaceplateCore can't use CryptoKit, which Windows lacks.
public enum SHA256 {
    public static func hex(_ data: Data) -> String {
        digest(data).map { String(format: "%02x", $0) }.joined()
    }

    public static func digest(_ data: Data) -> [UInt8] {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for i in (0..<8).reversed() { message.append(UInt8(truncatingIfNeeded: bitLength >> (UInt64(i) * 8))) }

        var w = [UInt32](repeating: 0, count: 64)
        message.withUnsafeBufferPointer { bytes in
            for chunk in stride(from: 0, to: bytes.count, by: 64) {
                for i in 0..<16 {
                    let b = chunk + i * 4
                    w[i] = UInt32(bytes[b]) << 24 | UInt32(bytes[b + 1]) << 16 | UInt32(bytes[b + 2]) << 8 | UInt32(bytes[b + 3])
                }
                for i in 16..<64 {
                    let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                    let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                    w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
                }
                var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
                for i in 0..<64 {
                    let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                    let ch = (e & f) ^ (~e & g)
                    let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                    let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                    let maj = (a & b) ^ (a & c) ^ (b & c)
                    let t2 = s0 &+ maj
                    (hh, g, f, e, d, c, b, a) = (g, f, e, d &+ t1, c, b, a, t1 &+ t2)
                }
                h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
                h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
            }
        }
        return h.flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> (24 - $0 * 8)) } }
    }

    @inline(__always) private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { x >> n | x << (32 - n) }

    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]
}
