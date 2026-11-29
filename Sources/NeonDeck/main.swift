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
deck.onChange = { config in
    settings.decks[0] = config
    SettingsStore.save(settings)
}
let menu = MenuController(deck: deck)

// For checking effects without the menu: `open NeonDeck.app --args -playEffect wave`
if let raw = UserDefaults.standard.string(forKey: "playEffect"), let kind = EffectKind(rawValue: raw) {
    Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in MainActor.assumeIsolated { deck.playEffect(kind) } }
}

app.run()
