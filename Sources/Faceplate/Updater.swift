import AppKit
import FaceplateCore

/// Updating on the Mac. FaceplateCore's `UpdateFlow` decides whether a release is newer, checks the download and
/// says what to show. This fetches from GitHub, unpacks with ditto, swaps the bundle in place and relaunches.
@MainActor
final class Updater {
    private(set) var flow = UpdateFlow(
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, platform: .mac)
    /// The menu and settings window redraw from `flow`.
    var onChange: (() -> Void)?
    private let deck: DeckController
    private var timer: Timer?

    init(deck: DeckController) { self.deck = deck }

    /// Checks shortly after launch, then looks hourly whether a day has passed since the last check.
    func start() {
        Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
    }

    /// Also called when settings change, so turning automatic checks on checks straight away.
    func checkIfDue() {
        if flow.isCheckDue(now: Date(), automatic: deck.config.checksForUpdates) { check(manual: false) }
    }

    /// The settings window's button and the menu's line.
    func perform() {
        switch flow.action {
        case .check: check(manual: true)
        case .install: confirmInstall()
        case .none: break
        }
    }

    private func check(manual: Bool) {
        guard flow.checkStarted(now: Date(), manual: manual) else { return }
        onChange?()
        Task {
            let result: Result<Data, UpdateError>
            do { result = .success(try await Self.fetch(Updates.latestReleaseURL)) } catch { result = .failure(Self.updateError(error)) }
            let outcome = flow.checkFinished(result)
            onChange?()
            switch outcome {
            case .quiet: break
            case .upToDate(let title, let text): Self.tell(title, text, style: .informational)
            case .failed(let title, let text): Self.tell(title, text, style: .warning)
            case .available: confirmInstall()
            }
        }
    }

    private func confirmInstall() {
        guard let update = flow.availableUpdate else { return }
        let (title, text) = UpdateFlow.confirmation(for: update)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Install and Restart")
        alert.addButton(withTitle: "Not Now")
        if update.pageURL != nil { alert.addButton(withTitle: "Release Notes") }
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: install()
        case .alertThirdButtonReturn: if let page = update.pageURL { NSWorkspace.shared.open(page) }
        default: break
        }
    }

    private func install() {
        guard let update = flow.installStarted() else { return }
        onChange?()
        Task {
            do {
                let work = try Self.workFolder()
                defer { try? FileManager.default.removeItem(at: work) }
                let archive = work.appendingPathComponent(update.archiveName)
                try await Self.download(update.archiveURL, to: archive)
                let sums = String(decoding: try await Self.fetch(update.checksumsURL), as: UTF8.self)
                try await Task.detached { try Updates.verify(Data(contentsOf: archive), named: update.archiveName, checksums: sums) }.value
                try await Self.install(archive: archive, expecting: update.version, work: work)
                relaunch()
            } catch {
                let (title, text) = flow.installFailed(Self.updateError(error))
                onChange?()
                Self.tell(title, text, style: .warning)
            }
        }
    }

    /// For checking the install without a release: `open Faceplate.app --args -installUpdate /path/to/Faceplate.zip`
    /// installs that zip, skipping the download and its checksum, and restarts.
    func installLocal(_ archive: URL) {
        Task {
            do {
                let work = try Self.workFolder()
                defer { try? FileManager.default.removeItem(at: work) }
                try await Self.install(archive: archive, expecting: nil, work: work)
                relaunch()
            } catch {
                Self.tell("Couldn't install the update", Self.updateError(error).description, style: .warning)
            }
        }
    }

    /// Opens the new bundle once this process has quit: `open` on a running app's path only brings it forward.
    private func relaunch() {
        let wait = Process()
        wait.executableURL = URL(fileURLWithPath: "/bin/sh")
        wait.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$0\"",
                          Bundle.main.bundleURL.path]
        do {
            try wait.run()
        } catch {
            Self.tell("Faceplate updated", "Open Faceplate again to start the new version.", style: .informational)
        }
        NSApp.terminate(nil)
    }

    // MARK: Steps

    /// Unpacks the archive, checks it's a whole Faceplate of the expected version, and swaps it in for this bundle.
    private nonisolated static func install(archive: URL, expecting version: AppVersion?, work: URL) async throws {
        let current = Bundle.main.bundleURL
        try checkReplaceable(current)
        let unpacked = work.appendingPathComponent("unpacked")
        try run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path], failure: "The download couldn't be unpacked.")
        let app = unpacked.appendingPathComponent("Faceplate.app")
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.badArchive("it holds no Faceplate.app")
        }
        if let version {
            let found = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
            guard found == version else { throw UpdateError.badArchive("it's version \(found?.description ?? "unknown"), not \(version)") }
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path], failure: "", error: .badArchive("its signature is broken"))
        do {
            _ = try FileManager.default.replaceItemAt(current, withItemAt: app)
        } catch {
            throw UpdateError.failed("Faceplate couldn't replace itself: \(error.localizedDescription)")
        }
    }

    /// The new bundle goes where this one is, so that folder must be one the user can change.
    private nonisolated static func checkReplaceable(_ bundle: URL) throws {
        // macOS runs an app opened straight from a download from a read-only copy.
        if bundle.path.contains("/AppTranslocation/") {
            throw UpdateError.failed("Faceplate is running from a temporary copy macOS made of the download. Move Faceplate to your Applications folder, open it from there, and try again.")
        }
        let folder = bundle.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path), FileManager.default.isWritableFile(atPath: bundle.path) else {
            throw UpdateError.failed("Faceplate can't replace itself in \(folder.path). Move it to a folder you can change, such as Applications, and try again.")
        }
    }

    /// On the same volume as the app, so the swap is a rename.
    private nonisolated static func workFolder() throws -> URL {
        try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: Bundle.main.bundleURL, create: true)
    }

    private nonisolated static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(Updates.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private nonisolated static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request(url))
        try checkStatus(response)
        return data
    }

    private nonisolated static func download(_ url: URL, to destination: URL) async throws {
        let (file, response) = try await URLSession.shared.download(for: request(url))
        try checkStatus(response)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    private nonisolated static func checkStatus(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode != 200 else { return }
        throw UpdateError.failed("GitHub answered with status \(http.statusCode).")
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String], failure: String, error: UpdateError? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw error ?? .failed(failure) }
    }

    private nonisolated static func updateError(_ error: Error) -> UpdateError {
        if let error = error as? UpdateError { return error }
        return .failed(error.localizedDescription)
    }

    private static func tell(_ title: String, _ text: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}
