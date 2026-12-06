import Foundation
import Testing
@testable import FaceplateCore

// MARK: Updates

private func release(_ tag: String, assets: [String] = ["Faceplate-v0.5.0-mac.zip", "Faceplate-v0.5.0-windows-x64.zip", "SHA256SUMS.txt"],
                     prerelease: Bool = false) -> Data {
    let list = assets.map { #"{"name": "\#($0)", "browser_download_url": "https://example.com/\#($0)", "size": 1}"# }
    return Data(#"""
    {"tag_name": "\#(tag)", "html_url": "https://github.com/mitchjd/faceplate/releases/tag/\#(tag)",
     "draft": false, "prerelease": \#(prerelease), "assets": [\#(list.joined(separator: ","))]}
    """#.utf8)
}

private let v040 = AppVersion("0.4.0")!

@Test func versionsCompareByNumberNotText() throws {
    #expect(AppVersion("v0.10.0")! > AppVersion("0.9.9")!)
    #expect(AppVersion("1.0")! == AppVersion("v1.0.0")!)
    #expect(AppVersion("0.4.1")! > v040)
    #expect(!(v040 < AppVersion("0.4")!))
    #expect(AppVersion("v0.4")?.description == "0.4.0")
    #expect(AppVersion("dev") == nil)
    #expect(AppVersion("0.5.0-beta") == nil)
    #expect(AppVersion("") == nil)
    #expect(AppVersion("0.0.0")?.isRelease == false)
}

@Test func aNewerReleaseOffersThisPlatformsArchive() throws {
    let mac = try #require(try Updates.update(fromLatestRelease: release("v0.5.0"), current: v040, platform: .mac))
    #expect(mac.version == AppVersion("0.5.0"))
    #expect(mac.archiveName == "Faceplate-v0.5.0-mac.zip")
    #expect(mac.checksumsURL.lastPathComponent == "SHA256SUMS.txt")
    let windows = try Updates.update(fromLatestRelease: release("v0.5.0"), current: v040, platform: .windows)
    #expect(windows?.archiveName == "Faceplate-v0.5.0-windows-x64.zip")
}

@Test func theSameOrAnOlderReleaseOrAPreReleaseOffersNothing() throws {
    #expect(try Updates.update(fromLatestRelease: release("v0.4.0"), current: v040, platform: .mac) == nil)
    #expect(try Updates.update(fromLatestRelease: release("v0.3.0"), current: v040, platform: .mac) == nil)
    #expect(try Updates.update(fromLatestRelease: release("v0.5.0", prerelease: true), current: v040, platform: .mac) == nil)
}

@Test func aReleaseMissingItsFilesOrUnreadableThrows() {
    #expect(throws: UpdateError.missingFile("SHA256SUMS.txt")) {
        try Updates.update(fromLatestRelease: release("v0.5.0", assets: ["Faceplate-v0.5.0-mac.zip"]), current: v040, platform: .mac)
    }
    #expect(throws: UpdateError.self) {
        try Updates.update(fromLatestRelease: release("v0.5.0", assets: ["SHA256SUMS.txt"]), current: v040, platform: .windows)
    }
    #expect(throws: UpdateError.unreadableRelease) {
        try Updates.update(fromLatestRelease: Data(#"{"message": "API rate limit exceeded"}"#.utf8), current: v040, platform: .mac)
    }
}

@Test func sha256MatchesKnownDigests() {
    #expect(SHA256.hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    #expect(SHA256.hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    // Two blocks of padding.
    #expect(SHA256.hex(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))
            == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    #expect(SHA256.hex(Data(repeating: 0x61, count: 1000)) == "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3")
}

@Test func aDownloadMustMatchItsChecksumLine() throws {
    let archive = Data("abc".utf8)
    let sums = """
    0000000000000000000000000000000000000000000000000000000000000000  Faceplate-v0.5.0-windows-x64.zip
    BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD *Faceplate-v0.5.0-mac.zip
    """
    try Updates.verify(archive, named: "Faceplate-v0.5.0-mac.zip", checksums: sums)
    #expect(throws: UpdateError.checksumMismatch) {
        try Updates.verify(archive, named: "Faceplate-v0.5.0-windows-x64.zip", checksums: sums)
    }
    #expect(throws: UpdateError.self) { try Updates.verify(archive, named: "other.zip", checksums: sums) }
}

@Test func aDevelopmentBuildNeverChecks() {
    for version in [nil, "dev", "0.0.0"] {
        var flow = UpdateFlow(version: version, platform: .mac)
        #expect(!flow.canUpdate)
        #expect(!flow.isCheckDue(now: Date(), automatic: true))
        let started = flow.checkStarted(now: Date(), manual: true)
        #expect(!started)
        #expect(flow.action == .none && flow.actionTitle == nil)
        #expect(flow.versionText == "Faceplate (development build)")
    }
}

@Test func automaticChecksRunAtLaunchThenDaily() {
    var flow = UpdateFlow(version: "0.4.0", platform: .mac)
    let start = Date(timeIntervalSince1970: 1_000_000)
    #expect(flow.isCheckDue(now: start, automatic: true))
    #expect(!flow.isCheckDue(now: start, automatic: false))
    let started = flow.checkStarted(now: start, manual: false)
    #expect(started)
    #expect(!flow.isCheckDue(now: start + Updates.checkInterval * 2, automatic: true), "one check at a time")
    let outcome = flow.checkFinished(.success(release("v0.4.0")))
    #expect(outcome == .quiet)
    #expect(flow.statusText == "Up to date.")
    #expect(!flow.isCheckDue(now: start + 3600, automatic: true))
    #expect(flow.isCheckDue(now: start + Updates.checkInterval, automatic: true))
}

@Test func aFoundUpdateShowsInTheMenuAndSettingsUntilInstalled() throws {
    var flow = UpdateFlow(version: "v0.4.0", platform: .windows)
    #expect(flow.trayTitle == nil)
    #expect(flow.action == .check && flow.actionTitle == "Check Now")
    _ = flow.checkStarted(now: Date(), manual: false)
    #expect(flow.action == .none)
    let outcome = flow.checkFinished(.success(release("v0.5.0")))
    #expect(outcome == .quiet, "automatic checks don't interrupt")
    #expect(flow.trayTitle?.title == "Install Update 0.5.0…" && flow.trayTitle?.enabled == true)
    #expect(flow.action == .install && flow.actionTitle == "Install 0.5.0…")

    let started = flow.installStarted()
    let update = try #require(started)
    #expect(update.archiveName.hasSuffix("-windows-x64.zip"))
    let again = flow.installStarted()
    #expect(again == nil, "one install at a time")
    #expect(flow.trayTitle?.enabled == false)
    let message = flow.installFailed(.checksumMismatch)
    #expect(message.text.contains("Nothing was changed"))
    #expect(flow.availableUpdate == update, "still on offer after a failure")
}

@Test func manualChecksAlwaysAnswer() {
    var flow = UpdateFlow(version: "0.4.0", platform: .mac)
    _ = flow.checkStarted(now: Date(), manual: true)
    guard case .upToDate(_, let text) = flow.checkFinished(.success(release("v0.4.0"))) else { Issue.record("no answer"); return }
    #expect(text.contains("0.4.0"))

    _ = flow.checkStarted(now: Date(), manual: true)
    guard case .failed = flow.checkFinished(.failure(.failed("offline"))) else { Issue.record("no failure"); return }
    #expect(flow.statusText.contains("offline"))

    _ = flow.checkStarted(now: Date(), manual: true)
    guard case .available(let update) = flow.checkFinished(.success(release("v0.5.0"))) else { Issue.record("no update"); return }
    #expect(UpdateFlow.confirmation(for: update).title == "Faceplate 0.5.0 is available")
}

@Test func aFailedAutomaticCheckKeepsAnUpdateAlreadyFound() {
    var flow = UpdateFlow(version: "0.4.0", platform: .mac)
    _ = flow.checkStarted(now: Date(), manual: false)
    _ = flow.checkFinished(.success(release("v0.5.0")))
    _ = flow.checkStarted(now: Date(), manual: false)
    let outcome = flow.checkFinished(.failure(.failed("offline")))
    #expect(outcome == .quiet)
    #expect(flow.availableUpdate?.version == AppVersion("0.5.0"))
}

@Test func checkingForUpdatesIsOnByDefaultAndForOlderSettings() throws {
    #expect(DeckConfig.default.checksForUpdates)
    let old = try JSONDecoder().decode(DeckConfig.self, from: Data("{}".utf8))
    #expect(old.checksForUpdates)
    #expect(SettingsLayout.item(.checkForUpdates, in: .default) != nil)
    #expect(SettingsLayout.trayMenu.contains(.update))
}
