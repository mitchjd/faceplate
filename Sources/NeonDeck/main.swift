import AppKit
import NeonCore

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var settings = SettingsStore.load()
let deck: DeckController
do {
    // v1 shows one deck. Settings already holds a list, so more decks means one controller per entry.
    deck = try DeckController(config: settings.decks[0])
} catch {
    let alert = NSAlert()
    alert.messageText = "NeonDeck can't start"
    alert.informativeText = "Metal setup failed: \(error)"
    alert.runModal()
    exit(1)
}
let settingsWindow = SettingsWindow(deck: deck)
let menu = MenuController(deck: deck) { settingsWindow.show() }
deck.onChange = { config in
    settings.decks[0] = config
    SettingsStore.save(settings)
    menu.deckChanged()
    settingsWindow.model.deckChanged()
}

/// Opening NeonDeck again from Finder or Launchpad brings the deck back. That's the way in if the
/// menu bar is too full to show NeonDeck's icon.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        MainActor.assumeIsolated { deck.update { $0.deckHidden = false } }
        return false
    }
}
let appDelegate = AppDelegate()
app.delegate = appDelegate
// The first tap can block on the system audio permission prompt. Push the window and menu bar item
// to the screen first, so NeonDeck is visible while the prompt waits.
DispatchQueue.main.async {
    CATransaction.flush()
    deck.start()
}

// For checking effects without the menu: `open NeonDeck.app --args -playEffect wave`
if let raw = UserDefaults.standard.string(forKey: "playEffect"), let kind = EffectKind(rawValue: raw) {
    Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in MainActor.assumeIsolated { deck.playEffect(kind) } }
}

// For checking the settings window without the menu: `open NeonDeck.app --args -openSettings effects`
if let raw = UserDefaults.standard.string(forKey: "openSettings") {
    DispatchQueue.main.async { settingsWindow.show(page: SettingsPage.ID(rawValue: raw)) }
}

// For screenshots of the menu bar menu: `NeonDeck -openMenu 5` opens it after 5 seconds.
let openMenuDelay = UserDefaults.standard.double(forKey: "openMenu")
if openMenuDelay > 0 {
    Timer.scheduledTimer(withTimeInterval: openMenuDelay, repeats: false) { _ in MainActor.assumeIsolated { menu.open() } }
}

app.run()
