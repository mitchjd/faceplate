import Foundation
import NeonCore
import NeonWin32

// Another NeonDeck is running. It has been told to show its deck.
guard nw_init() != 0 else { exit(0) }

var settings = SettingsStore.load()
let deck: DeckController
do {
    // v1 shows one deck. Settings already holds a list, so more decks means one controller per entry.
    deck = try DeckController(config: settings.decks[0])
} catch {
    nw_alert("NeonDeck can't start", "\(error)")
    exit(1)
}
deck.onChange = { config in
    settings.decks[0] = config
    SettingsStore.save(settings)
}
deck.start()

// For checking effects without the menu: `NeonDeck.exe -playEffect wave`
let arguments = CommandLine.arguments
if let i = arguments.firstIndex(of: "-playEffect"), i + 1 < arguments.count, let kind = EffectKind(rawValue: arguments[i + 1]) {
    deck.playEffect(kind)
}

nw_run()
