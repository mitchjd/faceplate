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

// For screenshots of the menu: `NeonDeck.exe -openMenu 2` opens it after 2 seconds.
if let i = arguments.firstIndex(of: "-openMenu"), i + 1 < arguments.count, let delay = Double(arguments[i + 1]) {
    deck.openMenu(after: delay)
}

// For CI: `NeonDeck.exe -smoke 8 report.txt` writes a short report after 8 seconds and quits.
if let i = arguments.firstIndex(of: "-smoke"), i + 2 < arguments.count, let seconds = Double(arguments[i + 1]) {
    let report = arguments[i + 2]
    deck.smokeTest(after: seconds) { lines in
        try? lines.joined(separator: "\n").write(toFile: report, atomically: true, encoding: .utf8)
        nw_quit()
    }
}

nw_run()
