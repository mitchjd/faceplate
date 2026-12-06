import AppKit
import FaceplateCore

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var settings = SettingsStore.load()
let deck: DeckController
do {
    // v1 shows one deck. Settings already holds a list, so more decks means one controller per entry.
    deck = try DeckController(config: settings.decks[0])
} catch {
    let alert = NSAlert()
    alert.messageText = "Faceplate can't start"
    alert.informativeText = "Metal setup failed: \(error)"
    alert.runModal()
    exit(1)
}
let updater = Updater(deck: deck)
let settingsWindow = SettingsWindow(deck: deck, updater: updater)
let menu = MenuController(deck: deck, updater: updater) { settingsWindow.show() }
deck.onChange = { config in
    settings.decks[0] = config
    SettingsStore.save(settings)
    menu.deckChanged()
    settingsWindow.model.deckChanged()
    updater.checkIfDue()
}
updater.onChange = { settingsWindow.model.updatesChanged() }

/// Opening Faceplate again from Finder or Launchpad brings the deck back. That's the way in if the
/// menu bar is too full to show Faceplate's icon.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        MainActor.assumeIsolated { deck.update { $0.deckHidden = false } }
        return false
    }

    /// Quitting plays the power-off animation first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard !quitting else { return .terminateLater }
            quitting = true
            deck.powerOff { NSApp.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
    }

    private var quitting = false
}
let nowPlaying = NowPlayingWatcher { deck.trackChanged($0) }
let appDelegate = AppDelegate()
app.delegate = appDelegate
// Start once the window and menu bar item are on screen. The tap itself is made off the main thread,
// so the deck keeps drawing while the system audio permission prompt waits.
DispatchQueue.main.async {
    deck.start()
    updater.start()
}


// For checking imports without the open panel: `open Faceplate.app --args -importFile /path/to/file.faceplate.json`.
// It changes the saved settings, as importing from Settings does.
if let path = UserDefaults.standard.string(forKey: "importFile"),
   let file = try? FaceplateFile.parse(Data(contentsOf: URL(fileURLWithPath: path))) {
    deck.update { $0.importing(file) }
}

// For checking effects without the menu: `open Faceplate.app --args -playEffect wave`. An imported picture plays by name.
if let raw = UserDefaults.standard.string(forKey: "playEffect"),
   let effect = EffectKind(rawValue: raw).map(PlayableEffect.kind) ?? deck.config.effects.pictures.first(where: { $0.name == raw }).map(PlayableEffect.picture) {
    Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in MainActor.assumeIsolated { deck.playEffect(effect) } }
}

// For checking the settings window without the menu: `open Faceplate.app --args -openSettings effects`
if let raw = UserDefaults.standard.string(forKey: "openSettings") {
    DispatchQueue.main.async { settingsWindow.show(page: SettingsPage.ID(rawValue: raw)) }
}

// For checking updates without a release: `open Faceplate.app --args -installUpdate /path/to/Faceplate.zip`
// replaces this Faceplate.app with the one in the zip and restarts.
if let path = UserDefaults.standard.string(forKey: "installUpdate") {
    DispatchQueue.main.async { updater.installLocal(URL(fileURLWithPath: path)) }
}

// For screenshots of the menu bar menu: `Faceplate -openMenu 5` opens it after 5 seconds.
let openMenuDelay = UserDefaults.standard.double(forKey: "openMenu")
if openMenuDelay > 0 {
    Timer.scheduledTimer(withTimeInterval: openMenuDelay, repeats: false) { _ in MainActor.assumeIsolated { menu.open() } }
}

app.run()
