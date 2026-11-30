import Foundation
import Testing
@testable import FaceplateCore

// MARK: Shared files: importing themes, display styles and scene pictures

private func parse(_ json: String) throws -> FaceplateFile { try FaceplateFile.parse(Data(json.utf8)) }

private let palms = ScenePicture(name: "Palms", rows: ["..#....#..", ".###..###.", "##########"])

@Test func aShortThemeTakesTheRestFromHeadUnitAndStaysInRange() throws {
    let file = try parse(##"{"themes": [{"name": "  Neon  ", "lit": "#FF3CC8", "glow": 9, "look": {"bloom": -1}}]}"##)
    let theme = try #require(file.themes.first)
    #expect(theme.name == "Neon")
    #expect(theme.lit == RGBA(1, 60 / 255, 200 / 255))
    #expect(theme.peak == Theme.presets[0].peak)
    #expect(theme.glow == 1.5)
    #expect(theme.look.bloom == 0)
    #expect(theme.look.bloomRadius == Look.headUnit.bloomRadius)
    // The unlit grid follows the bar color, faint enough that renderers never treat it as lit.
    #expect(theme.ghost.r == theme.lit.r && theme.ghost.a < 0.3)
    #expect(theme.accents.count == 2 && theme.meter.count == 3)
}

@Test func aFileThatIsJustOneThemeImportsToo() throws {
    let file = try parse(##"{"name": "Lone", "lit": {"r": 0.2, "g": 1, "b": 0.4, "a": 1}, "ghost": "#33FF6680"}"##)
    #expect(file.themes.map(\.name) == ["Lone"])
    #expect(file.themes[0].ghost.a <= 0.25)
}

@Test func filesThatArentFaceplateFilesSayWhy() {
    #expect(throws: FaceplateFile.ParseError.notJSON) { try parse("not json") }
    #expect(throws: FaceplateFile.ParseError.notJSON) { try parse("[1, 2]") }
    #expect(throws: FaceplateFile.ParseError.nothingToImport) { try parse(#"{"faceplate": 1}"#) }
    // A picture with nothing lit is dropped, which here leaves nothing.
    #expect(throws: FaceplateFile.ParseError.nothingToImport) { try parse(#"{"scenes": [{"name": "Blank", "rows": ["...."]}]}"#) }
}

@Test func stylesAndPicturesArePulledIntoShape() throws {
    let file = try parse(#"""
        {"styles": [{"name": "Huge", "bands": 5000, "rows": 1, "minHz": 15000, "maxHz": 16000}],
         "scenes": [{"rows": ["#", "x#x#", "##"]}]}
        """#)
    let style = try #require(file.styles.first).style
    #expect(style.bands == 96 && style.rows == 4)
    #expect(style.minHz < style.maxHz / 2)
    #expect(style.tilt == SpectrumStyle.headUnit.tilt)
    let picture = try #require(file.scenes.first)
    #expect(picture.name == "Imported Picture")
    #expect(picture.rows == ["#...", ".#.#", "##.."])
}

@Test func exportedThemesReadBackTheSame() throws {
    var deck = DeckConfig.default
    deck.theme = Theme.presets[1]
    let data = try deck.exportFile.encoded()
    #expect(String(decoding: data, as: UTF8.self).contains(##""lit" : "#FF9E1A""##))
    let back = try FaceplateFile.parse(data)
    #expect(back.themes.count == 1 && back.styles.isEmpty)
    let original = deck.displayTheme, read = back.themes[0]
    #expect(read.name == original.name && read.lit.hex == original.lit.hex && read.look == original.look)
    #expect(deck.exportFileName == "Amber VFD.faceplate.json")
}

@Test func importingSwitchesToTheNewThemeAndStyleAndKeepsPresetsIntact() throws {
    var deck = DeckConfig.default
    let wide = NamedStyle(name: "Wide", style: SpectrumStyle.headUnit.with { $0.bands = 48 })
    var neon = Theme.presets[3]
    neon.name = "Neon"
    var fake = Theme.presets[2]
    fake.name = "Head Unit"
    let result = deck.importing(FaceplateFile(themes: [neon, fake], styles: [wide], scenes: [palms]))
    #expect(result.themes == ["Neon", "Head Unit (Imported)"])
    #expect(result.message == "Imported 2 themes, 1 display style and 1 scene picture. Now showing Neon. Scene pictures play now and then, and from Play Now.")
    #expect(deck.theme.name == "Neon")
    #expect(deck.spectrumStyle.bands == 48 && deck.styleName == "Wide")
    #expect(deck.themes.count == Theme.presets.count + 2)
    #expect(deck.effects.enabledPictures == [palms])

    // The same name again replaces the earlier import.
    neon.lit = RGBA(0, 1, 0)
    deck.importing(FaceplateFile(themes: [neon]))
    #expect(deck.importedThemes.filter { $0.name == "Neon" }.count == 1)
    #expect(deck.theme.lit == RGBA(0, 1, 0))

    // Removing what's showing goes back to the presets.
    deck.removeTheme(named: "Neon")
    deck.removeStyle(named: "Wide")
    deck.removePicture(named: "Palms")
    #expect(deck.theme == Theme.presets[0])
    #expect(deck.spectrumStyle == .headUnit)
    #expect(deck.importedThemes.map(\.name) == ["Head Unit (Imported)"])
    #expect(deck.effects.pictures.isEmpty)
}

@Test func importsSurviveSavingAndLoading() throws {
    var deck = DeckConfig.default
    var neon = Theme.presets[0]
    neon.name = "Neon"
    deck.importing(FaceplateFile(themes: [neon], styles: [NamedStyle(name: "Tall", style: .headUnit.with { $0.rows = 30 })],
                                 scenes: [palms]))
    deck.effects.picturesOff = ["Palms"]
    let loaded = try Settings.parse(Settings(version: Settings.currentVersion, decks: [deck]).encoded())
    #expect(loaded.decks[0] == deck)
    // Settings saved before imports existed still load.
    let old = #"{"version": 1, "decks": [{"opacity": 0.8}]}"#
    #expect(try Settings.parse(Data(old.utf8)).decks[0].importedThemes.isEmpty)
}

@Test func importedPicturesPlayBehindTheBarsLikeTheBuiltInOnes() {
    var settings = EffectSettings(enabled: true, frequency: .often, kinds: [], pictures: [palms])
    var s = EffectScheduler(settings: settings, seed: 3)
    let started = runScheduler(&s, seconds: 40)
    #expect(!started.isEmpty && started.allSatisfy { $0.kind == .picture && $0.picture == palms })
    #expect(EffectKind.picture.drawsBehindAudio)
    let midway = ActiveEffect(kind: .picture, progress: 0.5, reversed: false, seed: 1, picture: palms)
    #expect(!litColumns(midway).isEmpty)
    #expect(settings.playable.last == .picture(palms))

    // Switched off, it no longer plays at random, but Play Now still offers it.
    settings.picturesOff = ["Palms"]
    #expect(settings.randomPool.isEmpty)
    s = EffectScheduler(settings: settings, seed: 3)
    #expect(runScheduler(&s, seconds: 40).isEmpty)
    #expect(settings.playable.contains(.picture(palms)))
    s.start(.picture(palms))
    #expect(s.active?.picture == palms)
}

@Test func theSettingsPagesListWhatWasImported() {
    var deck = DeckConfig.default
    #expect(SettingsLayout.item(.style, in: deck) == nil)
    var neon = Theme.presets[0]
    neon.name = "Neon"
    deck.importing(FaceplateFile(themes: [neon], styles: [NamedStyle(name: "Tall", style: .headUnit.with { $0.rows = 30 })],
                                 scenes: [palms]))
    let ids = SettingsLayout.pages(for: deck).flatMap(\.groups).flatMap(\.items).map(\.id)
    #expect(Set(ids).count == ids.count)
    for id in [SettingID.style, .removeTheme("Neon"), .removeStyle("Tall"), .removePicture("Palms"), .picture("Palms")] {
        #expect(ids.contains(id), "\(id)")
    }
    guard case .choice(let themes) = SettingsLayout.item(.theme, in: deck)?.control,
          case .toggle(let get, let set) = SettingsLayout.item(.picture("Palms"), in: deck)?.control,
          case .button(let remove) = SettingsLayout.item(.removeTheme("Neon"), in: deck)?.control else {
        Issue.record("missing controls"); return
    }
    #expect(themes.map(\.title).last == "Neon")
    #expect(SettingsLayout.item(.theme, in: deck)?.control.selectedIndex(in: deck) == themes.count - 1)
    #expect(get(deck))
    set(&deck, false)
    #expect(!get(deck) && deck.effects.randomPool.allSatisfy { $0 != .picture(palms) })
    remove(&deck)
    #expect(deck.importedThemes.isEmpty && deck.theme == Theme.presets[0])

    // Every control on the pages still reads back what it writes with imports present.
    for item in SettingsLayout.pages(for: deck).flatMap(\.groups).flatMap(\.items) {
        var config = deck
        if case .choice(let options) = item.control {
            for (i, option) in options.enumerated() {
                option.select(&config)
                #expect(item.control.selectedIndex(in: config) == i, "\(item.title): \(option.title)")
            }
        }
    }
}

extension SpectrumStyle {
    func with(_ change: (inout SpectrumStyle) -> Void) -> SpectrumStyle {
        var s = self
        change(&s)
        return s
    }
}

@Test func theExampleFileInTheDocsImports() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let file = try FaceplateFile.parse(Data(contentsOf: root.appendingPathComponent("docs/themes/sunset-strip.faceplate.json")))
    #expect(file.themes.map(\.name) == ["Sunset Strip"])
    #expect(file.styles.map(\.name) == ["Chunky"])
    #expect(file.scenes.map(\.name) == ["Palms"])
}
