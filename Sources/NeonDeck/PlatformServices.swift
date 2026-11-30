import AppKit
import NeonAudioMac
import NeonCore
import ServiceManagement

/// The apps "Listen To" can pick: regular apps that have opened audio. Shared by the menu and the settings window.
struct AudioApp: Identifiable {
    let id: BundleID
    let name: String
    let icon: NSImage?
    let playing: Bool

    /// Helper processes count toward their app, so Chrome is marked playing when its helper plays.
    static func running() -> [AudioApp] {
        let processes = ProcessList.all()
        let own = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var apps: [AudioApp] = []
        for p in processes {
            guard let raw = p.bundleID?.raw, raw != own, !seen.contains(raw),
                  let running = NSRunningApplication.runningApplications(withBundleIdentifier: raw).first,
                  running.activationPolicy == .regular else { continue }
            seen.insert(raw)
            let playing = processes.contains { q in
                guard q.isRunningOutput, let qid = q.bundleID?.raw else { return false }
                return qid == raw || qid.hasPrefix(raw + ".")
            }
            apps.append(AudioApp(id: BundleID(raw), name: running.localizedName ?? raw, icon: icon(for: running), playing: playing))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func name(of id: BundleID) -> String {
        NSRunningApplication.runningApplications(withBundleIdentifier: id.raw).first?.localizedName
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id.raw)?.deletingPathExtension().lastPathComponent
            ?? id.raw
    }

    private static func icon(for app: NSRunningApplication) -> NSImage? {
        guard let image = app.icon?.copy() as? NSImage else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

/// Open at Login. macOS owns this setting. It also appears in System Settings > General > Login Items,
/// so controls read the live state instead of keeping their own copy.
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nYou can also add NeonDeck in System Settings > General > Login Items."
            alert.runModal()
        }
    }
}

extension DeckController {
    /// One line on what the deck is listening to, or why it isn't.
    var statusText: String {
        if !config.needsAudio { return "Deck hidden. Not listening." }
        return switch feed.state {
        case .idle: "Not listening"
        case .running(.system): "Listening to all system audio"
        case .running(.app(let id)): "Listening to \(AudioApp.name(of: id))"
        case .sourceGone(let id): "\(AudioApp.name(of: id)) is closed. Showing all audio."
        case .failed(let reason): "Audio capture failed: \(reason)"
        }
    }
}
