import Foundation
import FaceplateCore
import FaceplateWin32

/// Updating on Windows. FaceplateCore's `UpdateFlow` decides whether a release is newer, checks the download and
/// says what to show. This fetches with WinHTTP on a worker thread, unpacks with Windows' own tar.exe, swaps the
/// files beside the exe and relaunches.
///
/// A running exe or DLL can't be overwritten, but it can be renamed. So each old file moves aside to `.old`, the
/// new one takes its place, and the next launch deletes the `.old` files once the old process has quit.
///
/// Work runs on threads and finishes on the main thread through `poll()`, which the deck calls every frame.
final class Updater {
    private(set) var flow: UpdateFlow
    /// The menu and settings window redraw from `flow`.
    var onChange: (() -> Void)?
    private unowned let deck: DeckController
    private let folder: URL
    private let finished = Finished()

    init(deck: DeckController) {
        self.deck = deck
        folder = Self.exeFolder
        let version = try? String(contentsOf: folder.appendingPathComponent("version.txt"), encoding: .utf8)
        flow = UpdateFlow(version: version, platform: .windows)
    }

    /// The folder holding Faceplate.exe and its DLLs.
    static var exeFolder: URL {
        var path = [CChar](repeating: 0, count: 2048)
        fp_exe_path(&path, Int32(path.count))
        return URL(fileURLWithPath: String(cString: path)).deletingLastPathComponent()
    }

    /// After an update, the files the old version left behind. Call at launch, once the old process has quit.
    static func cleanUp() {
        let folder = exeFolder, files = FileManager.default
        try? files.removeItem(at: folder.appendingPathComponent(workName))
        guard let all = files.enumerator(at: folder, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in all where url.pathExtension == "old" { try? files.removeItem(at: url) }
    }

    /// Call every frame. Checks when one is due, and finishes work the threads have done.
    func poll() {
        for done in finished.take() { done() }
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
        background {
            let result: Result<Data, UpdateError>
            do {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("faceplate-latest-release.json")
                defer { try? FileManager.default.removeItem(at: file) }
                try Self.get(Updates.latestReleaseURL, to: file)
                result = .success(try Data(contentsOf: file))
            } catch {
                result = .failure(Self.updateError(error))
            }
            return { [self] in
                let outcome = flow.checkFinished(result)
                onChange?()
                switch outcome {
                case .quiet: break
                case .upToDate(let title, let text): fp_inform(title, text)
                case .failed(let title, let text): fp_alert(title, text)
                case .available: confirmInstall()
                }
            }
        }
    }

    private func confirmInstall() {
        guard let offered = flow.availableUpdate else { return }
        let (title, text) = UpdateFlow.confirmation(for: offered)
        guard fp_confirm(title, text + "\n\nChoose OK to install it now.") != 0 else { return }
        guard let update = flow.installStarted() else { return }
        onChange?()
        let folder = folder
        background {
            do {
                let work = try Self.freshWorkFolder(in: folder)
                let archive = work.appendingPathComponent(update.archiveName)
                let sums = work.appendingPathComponent(Updates.checksumsName)
                try Self.get(update.archiveURL, to: archive)
                try Self.get(update.checksumsURL, to: sums)
                try Updates.verify(Data(contentsOf: archive), named: update.archiveName,
                                   checksums: String(decoding: Data(contentsOf: sums), as: UTF8.self))
                try Self.install(archive: archive, expecting: update.version, into: folder, work: work)
                return { [self] in relaunch(passing: []) }
            } catch {
                let failure = Self.updateError(error)
                return { [self] in
                    let (title, text) = flow.installFailed(failure)
                    onChange?()
                    fp_alert(title, text)
                }
            }
        }
    }

    /// For checking the install without a release: `Faceplate.exe -installUpdate Faceplate.zip` installs that
    /// zip, skipping the download and its checksum, and restarts with `relaunchArguments`.
    func installLocal(_ archive: URL, relaunchArguments: [String]) {
        let folder = folder
        background {
            do {
                let work = try Self.freshWorkFolder(in: folder)
                try Self.install(archive: archive, expecting: nil, into: folder, work: work)
                return { [self] in relaunch(passing: relaunchArguments) }
            } catch {
                let failure = Self.updateError(error)
                return { fp_alert("Couldn't install the update", failure.description) }
            }
        }
    }

    /// Starts the new exe, which waits for this one to quit, then quits.
    private func relaunch(passing arguments: [String]) {
        let next = Process()
        next.executableURL = folder.appendingPathComponent("Faceplate.exe")
        next.arguments = ["-waitFor", String(ProcessInfo.processInfo.processIdentifier)] + arguments
        do {
            try next.run()
        } catch {
            fp_inform("Faceplate updated", "Open Faceplate again to start the new version.")
        }
        deck.powerOff { fp_quit() }
    }

    // MARK: Steps

    /// Unpacked downloads, kept beside the exe so moving files in is a rename on the same drive.
    private static let workName = "update"

    private static func freshWorkFolder(in folder: URL) throws -> URL {
        let work = folder.appendingPathComponent(workName)
        try? FileManager.default.removeItem(at: work)
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            throw UpdateError.failed("Faceplate can't change its own folder, \(nativePath(folder)). Move the Faceplate folder somewhere you can change, such as your Documents, and try again.")
        }
        return work
    }

    private static func install(archive: URL, expecting version: AppVersion?, into folder: URL, work: URL) throws {
        let unpacked = work.appendingPathComponent("unpacked")
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        let windows = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows"
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: windows).appendingPathComponent("System32").appendingPathComponent("tar.exe")
        tar.arguments = ["-xf", nativePath(archive), "-C", nativePath(unpacked)]
        do {
            try tar.run()
            tar.waitUntilExit()
        } catch {
            throw UpdateError.failed("The download couldn't be unpacked: \(error)")
        }
        guard tar.terminationStatus == 0 else { throw UpdateError.failed("The download couldn't be unpacked.") }

        // The zip holds a Faceplate folder.
        let new = unpacked.appendingPathComponent("Faceplate")
        guard FileManager.default.fileExists(atPath: nativePath(new.appendingPathComponent("Faceplate.exe"))) else {
            throw UpdateError.badArchive("it holds no Faceplate.exe")
        }
        if let version {
            let text = try? String(contentsOf: new.appendingPathComponent("version.txt"), encoding: .utf8)
            guard text.flatMap(AppVersion.init) == version else {
                throw UpdateError.badArchive("it's version \(text ?? "unknown"), not \(version)")
            }
        }
        try swap(from: new, into: folder)
    }

    /// Moves every file of `new` into `folder`, renaming each old one to `.old` first. Puts everything back if a
    /// move fails, so a half-updated folder never runs.
    private static func swap(from new: URL, into folder: URL) throws {
        let files = FileManager.default
        let relative = try files.subpathsOfDirectory(atPath: nativePath(new)).filter { path in
            var isFolder: ObjCBool = false
            return files.fileExists(atPath: nativePath(new.appendingPathComponent(path)), isDirectory: &isFolder) && !isFolder.boolValue
        }
        var done: [(target: URL, old: URL?)] = []
        do {
            for path in relative {
                let source = new.appendingPathComponent(path), target = folder.appendingPathComponent(path)
                try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                var old: URL?
                if files.fileExists(atPath: nativePath(target)) {
                    let aside = target.appendingPathExtension("old")
                    try? files.removeItem(at: aside)
                    try files.moveItem(at: target, to: aside)
                    old = aside
                }
                done.append((target, old))
                try files.moveItem(at: source, to: target)
            }
        } catch {
            for (target, old) in done.reversed() {
                if let old {
                    try? files.removeItem(at: target)
                    try? files.moveItem(at: old, to: target)
                } else {
                    try? files.removeItem(at: target)
                }
            }
            throw UpdateError.failed("Faceplate couldn't replace its files, so it left them as they were: \(error)")
        }
    }

    private static func get(_ url: URL, to file: URL) throws {
        var error = [CChar](repeating: 0, count: 512)
        guard fp_http_get(url.absoluteString, nativePath(file), &error, Int32(error.count)) != 0 else {
            throw UpdateError.failed(String(cString: error))
        }
    }

    /// The path as Windows writes it, such as C:\Users\…, for the C layer and other programs.
    private static func nativePath(_ url: URL) -> String {
        url.withUnsafeFileSystemRepresentation { String(cString: $0!) }
    }

    private static func updateError(_ error: Error) -> UpdateError {
        (error as? UpdateError) ?? .failed("\(error)")
    }

    // MARK: Threads

    /// Runs `work` on a new thread. The closure it returns runs on the main thread at the next `poll()`.
    private func background(_ work: @escaping () -> () -> Void) {
        let finished = finished
        Thread { finished.add(work()) }.start()
    }

    /// Closures waiting for the main thread.
    private final class Finished: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: [() -> Void] = []

        func add(_ done: @escaping () -> Void) {
            lock.lock()
            waiting.append(done)
            lock.unlock()
        }

        func take() -> [() -> Void] {
            lock.lock()
            defer { lock.unlock() }
            let all = waiting
            waiting = []
            return all
        }
    }
}
