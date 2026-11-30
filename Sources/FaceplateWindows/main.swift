import Foundation
import FaceplateCore
import FaceplateWin32

// Another Faceplate is running. It has been told to show its deck.
guard fp_init() != 0 else { exit(0) }

var settings = SettingsStore.load()
let deck: DeckController
do {
    // v1 shows one deck. Settings already holds a list, so more decks means one controller per entry.
    deck = try DeckController(config: settings.decks[0])
} catch {
    fp_alert("Faceplate can't start", "\(error)")
    exit(1)
}
deck.onChange = { config in
    settings.decks[0] = config
    SettingsStore.save(settings)
}
// NeonDeck, Faceplate's old name, may still be set to open at login.
_ = fp_login_item_take_over_legacy()
deck.start()

let arguments = CommandLine.arguments

// For checking imports without the open dialog: `Faceplate.exe -importFile theme.faceplate.json`.
// It changes the saved settings, as importing from the menu does.
if let i = arguments.firstIndex(of: "-importFile"), i + 1 < arguments.count,
   let file = try? FaceplateFile.parse(Data(contentsOf: URL(fileURLWithPath: arguments[i + 1]))) {
    deck.update { $0.importing(file) }
}

// For checking effects without the menu: `Faceplate.exe -playEffect wave`. An imported picture plays by name.
if let i = arguments.firstIndex(of: "-playEffect"), i + 1 < arguments.count {
    let raw = arguments[i + 1]
    if let effect = EffectKind(rawValue: raw).map(PlayableEffect.kind)
        ?? deck.config.effects.pictures.first(where: { $0.name == raw }).map(PlayableEffect.picture) {
        deck.playEffect(effect)
    }
}

// For checking the settings window without the menu: `Faceplate.exe -openSettings effects`
if let i = arguments.firstIndex(of: "-openSettings"), i + 1 < arguments.count {
    deck.settings.show(page: SettingsPage.ID(rawValue: arguments[i + 1]))
}

// For screenshots of the menu: `Faceplate.exe -openMenu 2` opens it after 2 seconds.
if let i = arguments.firstIndex(of: "-openMenu"), i + 1 < arguments.count, let delay = Double(arguments[i + 1]) {
    deck.openMenu(after: delay)
}

// For CI: `Faceplate.exe -smoke 8 report.txt` writes a short report after 8 seconds and quits.
if let i = arguments.firstIndex(of: "-smoke"), i + 2 < arguments.count, let seconds = Double(arguments[i + 1]) {
    let report = arguments[i + 2]
    deck.smokeTest(after: seconds) { lines in
        try? lines.joined(separator: "\n").write(toFile: report, atomically: true, encoding: .utf8)
        fp_quit()
    }
}

fp_run()
