import Foundation
import Testing
@testable import FaceplateCore

let rate = 48_000.0
let dt = 1.0 / 60

func sine(_ hz: Double, amplitude: Float = 1) -> [Float] {
    (0..<SpectrumAnalyzer.fftSize).map { amplitude * Float(sin(2 * .pi * hz * Double($0) / rate)) }
}

func run(_ a: inout SpectrumAnalyzer, _ samples: [Float], seconds: Double) -> SpectrumFrame {
    var frame = SpectrumFrame.silent(bands: a.style.bands)
    for _ in 0..<Int(seconds / dt) { frame = a.process(samples, dt: dt) }
    return frame
}

func band(containing hz: Double, _ style: SpectrumStyle) -> Int {
    let binHz = rate / Double(SpectrumAnalyzer.fftSize)
    let bins = SpectrumAnalyzer.bandBins(style: style, sampleRate: rate, fftSize: SpectrumAnalyzer.fftSize)
    return bins.firstIndex { $0.contains(Int((hz / binHz).rounded())) }!
}

@Test func fullScaleSineFillsItsBandAndLeavesDistantBandsLow() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let frame = run(&a, sine(1000), seconds: 0.5)
    let hit = band(containing: 1000, .headUnit)
    #expect(frame.levels[hit] > 0.95)
    #expect(frame.levels[0] < 0.2)
    #expect(frame.levels[SpectrumStyle.headUnit.bands - 1] < 0.2)
}

@Test func quieterSineDrawsAShorterBar() {
    var style = SpectrumStyle.headUnit
    style.autoGainDB = 0
    var loud = SpectrumAnalyzer(style: style, sampleRate: rate)
    var quiet = SpectrumAnalyzer(style: style, sampleRate: rate)
    let hit = band(containing: 1000, style)
    let l = run(&loud, sine(1000), seconds: 0.5).levels[hit]
    let q = run(&quiet, sine(1000, amplitude: 0.063), seconds: 0.5).levels[hit]  // -24 dB
    #expect(abs(q - Float(1 + 24 / style.floorDB)) < 0.09)
    #expect(q < l)
}

/// Tones across the spectrum, louder in the bass like most music, at `volume`.
func mix(volume: Float) -> [Float] {
    let tones: [(Double, Float)] = [(60, 0.3), (150, 0.25), (400, 0.2), (1000, 0.15), (2500, 0.1), (6000, 0.07), (12_000, 0.05)]
    return (0..<SpectrumAnalyzer.fftSize).map { i in
        volume * tones.reduce(0) { $0 + $1.1 * Float(sin(2 * .pi * $1.0 * Double(i) / rate)) }
    }
}

@Test func autoGainShowsTheSameMusicTheSameAtAnyVolumeWithinItsLimit() {
    func heights(_ volume: Float) -> [Float] {
        var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
        return run(&a, mix(volume: volume), seconds: 4).levels
    }
    func mean(_ levels: [Float]) -> Float { levels.reduce(0, +) / Float(levels.count) }
    let loud = heights(1), quiet = heights(0.05)  // -26 dB
    // Loud music no longer fills the display, and quiet music fills it as much.
    #expect(mean(loud) > 0.2 && mean(loud) < 0.6, "\(loud)")
    // Within about a segment: bars round to whole segments.
    #expect(abs(mean(loud) - mean(quiet)) < 0.08, "\(loud)\n\(quiet)")
    // The tones still stand above the bands between them.
    #expect(loud.max()! - loud.min()! > 0.4)
    // Past the limit, very quiet music shows lower.
    #expect(mean(heights(0.001)) < mean(loud) - 0.1)
}

@Test func barsMoveWholeSegmentsOnTicksAndClimbSegmentBySegment() {
    let style = SpectrumStyle.headUnit
    var a = SpectrumAnalyzer(style: style, sampleRate: rate)
    let hit = band(containing: 1000, style)
    var heights: [Float] = []
    for _ in 0..<12 { heights.append(a.process(sine(1000), dt: dt).levels[hit]) }
    // At 60 fps a 30 Hz tick changes the picture every other frame.
    let changes = zip(heights, heights.dropFirst()).map { $0 != $1 }
    #expect(!zip(changes, changes.dropFirst()).contains { $0 && $1 }, "\(heights)")
    // Every height is a whole number of segments, and a tick climbs no more than riseRate allows.
    let rows = Float(style.rows), most = Float(style.riseRate * style.tick) * rows
    #expect(heights.allSatisfy { ($0 * rows).rounded() == $0 * rows })
    #expect(zip(heights, heights.dropFirst()).allSatisfy { $1 - $0 <= (most + 1) / rows })
    #expect(heights.last! > heights.first!)
}

@Test func aBarHoldsItsSegmentThroughSmallWobbles() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let hit = band(containing: 1000, .headUnit)
    // About a third of a segment up and down, every frame.
    let high = sine(1000, amplitude: 0.0316), low = sine(1000, amplitude: 0.0316 * 0.89)
    var seen = Set<Float>()
    for i in 0..<240 {
        let level = a.process(i % 2 == 0 ? high : low, dt: dt).levels[hit]
        if i > 120 { seen.insert(level) }
    }
    #expect(seen.count == 1)
}

@Test func silenceEmptiesTheBarsWithinTheDecayTime() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    _ = run(&a, sine(1000), seconds: 0.5)
    let silence = [Float](repeating: 0, count: SpectrumAnalyzer.fftSize)
    let frame = run(&a, silence, seconds: 1 / SpectrumStyle.headUnit.decayPerSecond + 0.05)
    #expect(frame.levels.allSatisfy { $0 == 0 })
}

@Test func peakCapHoldsThenFalls() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let hit = band(containing: 1000, .headUnit)
    let top = run(&a, sine(1000), seconds: 0.5).peaks[hit]
    let silence = [Float](repeating: 0, count: SpectrumAnalyzer.fftSize)
    let held = run(&a, silence, seconds: SpectrumStyle.headUnit.peakHold - 0.1)
    #expect(held.peaks[hit] == top)
    #expect(held.levels[hit] < top)
    let fallen = run(&a, silence, seconds: 0.5)
    #expect(fallen.peaks[hit] < top)
}

@Test func settingsRoundTrip() throws {
    var s = Settings.default
    s.decks[0].source = .app(BundleID("com.spotify.client"))
    s.decks[0].theme = Theme.presets[1]
    s.decks[0].frame = WindowFrame(x: 10, y: 20, width: 600, height: 200)
    #expect(try Settings.parse(s.encoded()) == s)
}

@Test func settingsRejectUnknownVersionAndEmptyDecks() throws {
    var s = Settings.default
    s.version = 99
    #expect(throws: Settings.ParseError.unsupportedVersion(99)) { try Settings.parse(s.encoded()) }
    s = Settings.default
    s.decks = []
    #expect(throws: Settings.ParseError.noDecks) { try Settings.parse(s.encoded()) }
}

// MARK: Effects

func runScheduler(_ s: inout EffectScheduler, seconds: Double) -> [ActiveEffect] {
    var started: [ActiveEffect] = []
    var wasActive = false
    for _ in 0..<Int(seconds / dt) {
        let e = s.step(dt: dt)
        if let e, !wasActive { started.append(e) }
        wasActive = e != nil
    }
    return started
}

@Test func disabledOrEmptyEffectsNeverPlay() {
    var off = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .often, kinds: [.wave]), seed: 1)
    #expect(runScheduler(&off, seconds: 300).isEmpty)
    var none = EffectScheduler(settings: EffectSettings(enabled: true, frequency: .often, kinds: []), seed: 1)
    #expect(runScheduler(&none, seconds: 300).isEmpty)
}

@Test func effectsArriveAtTheChosenFrequencyAndOnlyChosenKinds() {
    var s = EffectScheduler(settings: EffectSettings(enabled: true, frequency: .often, kinds: [.wave, .scan]), seed: 7)
    let started = runScheduler(&s, seconds: 600)
    // "Often" averages one per 15 s of waiting, plus each effect's own running time.
    #expect((20...60).contains(started.count))
    #expect(started.allSatisfy { [.wave, .scan].contains($0.kind) })
}

@Test func anEffectEndsAfterItsDuration() {
    var s = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: []), seed: 3)
    s.start(.scan)
    #expect(s.step(dt: dt) != nil)
    _ = runScheduler(&s, seconds: EffectKind.scan.duration)
    #expect(s.step(dt: dt) == nil)
}

func litColumns(_ e: ActiveEffect, bands: Int = 32, rows: Int = 20) -> [Int] {
    (0..<bands).filter { b in (0..<rows).contains { r in EffectPattern.accent(e, band: b, row: r, bands: bands, rows: rows) != .off } }
}

@Test func waveAndScanTravelLeftToRightOrReversed() {
    for kind in [EffectKind.wave, .scan] {
        let early = litColumns(ActiveEffect(kind: kind, progress: 0.25, reversed: false, seed: 1))
        let late = litColumns(ActiveEffect(kind: kind, progress: 0.6, reversed: false, seed: 1))
        #expect(!early.isEmpty && !late.isEmpty)
        #expect(early.max()! < late.max()!)
        let reversed = litColumns(ActiveEffect(kind: kind, progress: 0.25, reversed: true, seed: 1))
        #expect(reversed.min()! > early.min()!)
    }
}

@Test func everyEffectKindLightsCellsMidway() {
    for kind in EffectKind.playable {
        #expect(!litColumns(ActiveEffect(kind: kind, progress: 0.5, reversed: false, seed: 42)).isEmpty, "\(kind)")
    }
}

// MARK: Orientation

@Test func orientationMovesTheFloorToTheMatchingEdge() {
    let floor = UnitRect(x: 0, y: 0, width: 1, height: 0.25)
    #expect(Orientation.up.apply(to: floor) == floor)
    #expect(Orientation.right.apply(to: floor) == UnitRect(x: 0, y: 0, width: 0.25, height: 1))     // bars grow right
    #expect(Orientation.down.apply(to: floor) == UnitRect(x: 0, y: 0.75, width: 1, height: 0.25))   // bars grow down
    #expect(Orientation.left.apply(to: floor) == UnitRect(x: 0.75, y: 0, width: 0.25, height: 1))   // bars grow left
    #expect(Orientation.right.apply(to: .full) == .full)
}

// MARK: Saved settings

@Test func decksSavedBeforeNewFieldsKeepTheirValues() throws {
    let old = """
    {"version":1,"decks":[{"source":{"system":{}},"opacity":0.7,"alwaysOnTop":false,"clickThrough":false,
     "frame":{"x":10,"y":20,"width":600,"height":200},
     "layout":[{"element":{"spectrum":{"_0":{"bands":32,"rows":20,"tilt":0.45,"minHz":40,"maxHz":16000,"floorDB":-60,
       "attackTime":0.02,"decayPerSecond":1.6,"peakHold":0.6,"peakFallPerSecond":0.8}}},"rect":{"x":0,"y":0,"width":1,"height":1}}],
     "theme":{"name":"Amber VFD","lit":{"r":1,"g":0.62,"b":0.1,"a":1},"peak":{"r":1,"g":0.9,"b":0.6,"a":1},
       "ghost":{"r":1,"g":0.62,"b":0.1,"a":0.07},"background":{"r":0.03,"g":0.02,"b":0.01,"a":1},"glow":0.5}}]}
    """
    let deck = try Settings.parse(Data(old.utf8)).decks[0]
    #expect(deck.opacity == 0.7)
    #expect(deck.alwaysOnTop == false)
    #expect(deck.frame == WindowFrame(x: 10, y: 20, width: 600, height: 200))
    #expect(deck.theme.accents == Theme.presets[1].accents)
    #expect(deck.orientation == .up)
    #expect(deck.background == .off)
    #expect(deck.effects == .default)
    // A built-in theme loads as this version defines it, not as the copy saved back then.
    #expect(deck.theme == Theme.presets[1])
    #expect(deck.deckHidden == false)
    #expect(deck.spectrumStyle.gapX == SpectrumStyle.headUnit.gapX)
}

@Test func sizePresetsGrowAndTurnWithOrientation() {
    let widths = DeckSize.allCases.map { $0.dimensions(for: .up).width }
    #expect(widths == widths.sorted())
    #expect(DeckSize.medium.dimensions(for: .up) == (600, 200))
    #expect(DeckSize.medium.dimensions(for: .left) == (200, 600))
}

@Test func waveColumnsRiseAndFallAsTheWavePasses() {
    // A wave that only slides past would lift a column once. A travelling wave makes it bob several times.
    let band = 16, bands = 32, rows = 20
    let heights = stride(from: 0.0, through: 1.0, by: 0.005).map { p in
        let e = ActiveEffect(kind: .wave, progress: p, reversed: false, seed: 1)
        return (0..<rows).last { EffectPattern.accent(e, band: band, row: $0, bands: bands, rows: rows) != .off }.map { $0 + 1 } ?? 0
    }
    var crests = 0
    var rising = false
    for (a, b) in zip(heights, heights.dropFirst()) where a != b {
        if b < a && rising { crests += 1 }
        rising = b > a
    }
    #expect(crests >= 3, "column heights over time: \(heights)")
}

// MARK: Look adjustment and labels

@Test func lookAdjustmentScalesTheThemeAndNoneChangesNothing() {
    let theme = Theme.presets[0]
    #expect(theme.adjusted(.none) == theme)
    let off = theme.adjusted(LookAdjustment(glow: 0, afterglow: 0, scanlines: 0))
    #expect(off.look.bloom == 0 && off.glow == 0 && off.look.afterglow == 0 && off.look.scanlines == 0)
    let double = theme.adjusted(LookAdjustment(glow: 2, afterglow: 1, scanlines: 1))
    #expect(double.look.bloom == theme.look.bloom * 2)
    #expect(double.look.afterglow == theme.look.afterglow)
}

@Test func saturationGreysOrIntensifiesEveryThemeColorAndOldAdjustmentsLoad() throws {
    let theme = Theme.presets[0]
    let grey = theme.adjusted(LookAdjustment(glow: 1, afterglow: 1, scanlines: 1, saturation: 0))
    for c in [grey.lit, grey.peak, grey.ghost, grey.background, grey.trail] + grey.accents + grey.meter {
        #expect(abs(c.r - c.g) < 1e-5 && abs(c.g - c.b) < 1e-5)
    }
    #expect(grey.ghost.a == theme.ghost.a)
    let vivid = theme.adjusted(LookAdjustment(glow: 1, afterglow: 1, scanlines: 1, saturation: 2))
    #expect(vivid.trail.g < theme.trail.g && vivid.trail.r == 1)
    for c in [vivid.lit, vivid.peak] + vivid.meter { #expect([c.r, c.g, c.b].allSatisfy { (0...1).contains($0) }) }
    let old = try JSONDecoder().decode(LookAdjustment.self, from: Data(#"{"glow":0.5,"afterglow":1,"scanlines":1}"#.utf8))
    #expect(old == LookAdjustment(glow: 0.5, afterglow: 1, scanlines: 1))
}

@Test func frequencyLabelsAreOrderedSpacedAndUnderTheirBands() {
    let labels = FrequencyLabels.labels(for: .headUnit)
    #expect(labels.map(\.text) == ["60", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"])
    #expect(zip(labels, labels.dropFirst()).allSatisfy { $1.u - $0.u >= 0.08 })
    #expect(labels.allSatisfy { (0...1).contains($0.u) })
    // A narrower range drops labels outside it.
    var narrow = SpectrumStyle.headUnit
    (narrow.minHz, narrow.maxHz) = (100, 5000)
    #expect(FrequencyLabels.labels(for: narrow).map(\.text) == ["125", "250", "500", "1K", "2K", "4K"])
}

@Test func labelToggleSplitsAndRestoresTheLayout() {
    var deck = DeckConfig.default
    #expect(deck.showsFrequencyLabels)
    var style = SpectrumStyle.headUnit
    style.bands = 24
    deck.layout[0].element = .spectrum(style)
    deck.showsFrequencyLabels = false
    #expect(deck.layout == [PlacedElement(element: .spectrum(style), rect: .full)])
    deck.showsFrequencyLabels = true
    #expect(deck.spectrumStyle == style)
    #expect(deck.layout.count == 2)
}

// MARK: Per-theme looks, hiding, and the menu bar meter

@Test func eachThemeKeepsItsOwnLookTweak() {
    var deck = DeckConfig.default
    deck.theme = Theme.presets[2]
    deck.lookAdjustment.glow = 0.5
    deck.theme = Theme.presets[1]
    #expect(deck.lookAdjustment == .none)
    #expect(deck.displayTheme == Theme.presets[1])
    deck.theme = Theme.presets[2]
    #expect(deck.lookAdjustment.glow == 0.5)
    // Back at 100%, the theme has no tweak left over.
    deck.lookAdjustment = .none
    #expect(deck.lookAdjustments.isEmpty)
}

@Test func theOldSharedLookTweakMovesToTheSavedTheme() throws {
    var deck = DeckConfig.default
    deck.theme = Theme.presets[3]
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(deck)) as! [String: Any]
    json.removeValue(forKey: "lookAdjustments")
    json["lookAdjustment"] = ["glow": 0.4, "afterglow": 1, "scanlines": 1.5]
    let loaded = try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(loaded.lookAdjustments == [Theme.presets[3].name: LookAdjustment(glow: 0.4, afterglow: 1, scanlines: 1.5)])
}

@Test func hidingTheDeckStopsTheAudioUnlessTheMenuBarShowsBars() {
    var deck = DeckConfig.default
    #expect(deck.menuBarDisplay == .barsWhenHidden)
    #expect(deck.needsAudio && !deck.menuBarShowsBars)
    deck.deckHidden = true
    #expect(deck.needsAudio && deck.menuBarShowsBars)
    deck.menuBarDisplay = .icon
    #expect(!deck.needsAudio && !deck.menuBarShowsBars)
    deck.menuBarDisplay = .bars
    deck.deckHidden = false
    #expect(deck.needsAudio && deck.menuBarShowsBars)
}

@Test func miniMeterShowsTheLoudestBandInEachColumn() {
    var frame = SpectrumFrame.silent(bands: 32)
    frame.levels[5] = 0.5     // column 1 of 8
    frame.levels[6] = 1.0     // the louder band in the same column wins
    frame.peaks[30] = 0.9     // a peak with no level, in the last column
    let columns = MiniMeter.columns(frame, count: 8, rows: 6)
    #expect(columns.count == 8)
    #expect(columns[1].lit == 6)
    #expect(columns[0] == MiniMeter.Column(lit: 0, peak: nil))
    #expect(columns[7] == MiniMeter.Column(lit: 0, peak: 5))
    #expect(MiniMeter.columns(.silent(bands: 32), count: 7, rows: 6).allSatisfy { $0.lit == 0 && $0.peak == nil })
}

@Test func menuBarMeterDefaultsToWideAndExtraWideShowsEveryBand() {
    #expect(DeckConfig.default.menuBarWidth == .wide)
    let widths = MenuBarWidth.allCases.map(\.columns)
    #expect(widths == widths.sorted())
    var frame = SpectrumFrame.silent(bands: 32)
    for b in 0..<32 { frame.levels[b] = Float(b) / 31 }
    let lit = MiniMeter.columns(frame, count: MenuBarWidth.extraWide.columns, rows: 6).map(\.lit)
    #expect(lit == (0..<32).map { Int((Float($0) / 31 * 6).rounded()) })
}

// MARK: Portable core: FFT, cell grid, scene

@Test func fftMatchesADirectFourierTransform() {
    let n = 64
    let fft = FFT(size: n)
    let input = (0..<n).map { i in Float(sin(Double(i) * 0.7) + 0.3 * cos(Double(i) * 2.1)) }
    var out = [Float](repeating: 0, count: n / 2), re = [Float](repeating: 0, count: n), im = re
    fft.magnitudes(of: input, into: &out, re: &re, im: &im)
    for k in 0..<n / 2 {
        var sr = 0.0, si = 0.0
        for (i, x) in input.enumerated() {
            sr += Double(x) * cos(2 * .pi * Double(k * i) / Double(n))
            si -= Double(x) * sin(2 * .pi * Double(k * i) / Double(n))
        }
        #expect(abs(Double(out[k]) - (sr * sr + si * si).squareRoot()) < 1e-3, "bin \(k)")
    }
}

private func frame(level: Float, peak: Float, trail: Float = 0, bands: Int = 32) -> SpectrumFrame {
    SpectrumFrame(levels: Array(repeating: level, count: bands), peaks: Array(repeating: peak, count: bands),
                  trail: Array(repeating: trail, count: bands))
}

/// The theme for counting segments by color. Options without the gradient draw every bar segment in `lit`.
let flatTheme = Theme.presets[0]

/// Head Unit's style on the 32 by 20 grid these tests count on, whatever the preset's own size.
let gridStyle: SpectrumStyle = {
    var s = SpectrumStyle.headUnit
    (s.bands, s.rows) = (32, 20)
    return s
}()

private let background = DeckOptions(background: .panel, trail: false, sideMeters: false)

@Test func cellGridLightsLevelsAndPeakCapsInTheThemeColors() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    grid.update(frame(level: 0.5, peak: 0.8), effect: nil, style: style, theme: theme, options: .plain, dt: 1.0 / 60)
    // Half of 20 rows lit plus one peak cap, in every band.
    #expect(grid.cells.count == 32 * 11)
    #expect(grid.cells.filter { $0.color == theme.lit }.count == 32 * 10)
    #expect(grid.cells.filter { $0.color == theme.peak }.count == 32)
    #expect(grid.cells.allSatisfy { (0...1).contains($0.u0) && $0.u0 < $0.u1 && $0.v0 < $0.v1 })
}

@Test func switchedOffSegmentsFadeOverTheAfterglowThenDisappear() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    grid.update(frame(level: 1, peak: 0), effect: nil, style: style, theme: theme, options: .plain, dt: 1.0 / 60)
    grid.update(frame(level: 0, peak: 0), effect: nil, style: style, theme: theme, options: .plain, dt: 1.0 / 60)
    #expect(grid.cells.count == 32 * 20)
    #expect(grid.cells.allSatisfy { $0.color.a < 1 && $0.color.a > 0.5 })
    for _ in 0..<60 {
        grid.update(frame(level: 0, peak: 0), effect: nil, style: style, theme: theme, options: .plain, dt: 1.0 / 60)
    }
    #expect(grid.cells.isEmpty)
}

@Test func theUnlitGridShowsOnlyWithTheBackground() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    grid.update(frame(level: 0, peak: 0), effect: nil, style: style, theme: theme, options: .plain, dt: 1.0 / 60)
    #expect(grid.cells.isEmpty)
    grid.update(frame(level: 0, peak: 0), effect: nil, style: style, theme: theme, options: background, dt: 1.0 / 60)
    #expect(grid.cells.count == 32 * 20)
    // The grid is the theme's ghost color, full strength at the front and fading toward the back.
    let front = grid.cells.filter { $0.v0 < 0.05 }, back = grid.cells.filter { $0.v1 > 0.95 }
    #expect(front.allSatisfy { $0.color == theme.ghost })
    #expect(back.allSatisfy { $0.color.a < theme.ghost.a * 0.7 && $0.color.r == theme.ghost.r })
}

@Test func effectCellsTakeTheAccentColorsOverTheAudio() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    let scan = ActiveEffect(kind: .scan, progress: 0.4, reversed: false, seed: 1)
    grid.update(frame(level: 1, peak: 0), effect: scan, style: style, theme: theme, options: .plain, dt: 1.0 / 60)
    let accents = Set(theme.accents)
    #expect(grid.cells.contains { accents.contains($0.color) })
    #expect(grid.cells.contains { $0.color == theme.lit })
}

@Test func sceneTurnsViewportsAndRepeatsItselfOnceSettled() {
    var config = DeckConfig.default
    config.orientation = .right
    var scene = DeckScene()
    let update = { (scene: inout DeckScene) in
        scene.update(layout: config.layout, orientation: config.orientation, theme: config.displayTheme, options: .plain,
                     frame: frame(level: 0, peak: 0), effect: nil, dt: 1.0 / 60)
    }
    update(&scene)
    #expect(scene.items.count == 2)
    #expect(scene.items.map(\.viewport) == config.layout.map { Orientation.right.apply(to: $0.rect) })
    guard case .labels(let labels) = scene.items[1].content else { Issue.record("labels missing"); return }
    #expect(labels == FrequencyLabels.labels(for: .headUnit))
    // Silence with nothing fading gives the same items, which is how renderers know to skip a frame.
    let before = scene.items
    update(&scene)
    #expect(scene.items == before)
}

/// FaceplateCore is shared by the Mac and Windows apps, so it may only import what Swift provides on both.
@Test func faceplateCoreImportsOnlyPortableModules() throws {
    let portable: Set<String> = ["Foundation", "Synchronization"]
    // Built without "..", which Foundation on Windows doesn't resolve when listing a directory.
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let dir = root.appendingPathComponent("Sources").appendingPathComponent("FaceplateCore")
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
    #expect(!files.isEmpty)
    for file in files {
        for line in try String(contentsOf: file, encoding: .utf8).split(whereSeparator: \.isNewline) where line.hasPrefix("import ") {
            let module = String(line.dropFirst("import ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(portable.contains(module), "\(file.lastPathComponent) imports \(module)")
        }
    }
}

// MARK: After 90s JDM head units: cuts, the bass trail, the purple grid, power-on, scenes, side meters

let silence = [Float](repeating: 0, count: SpectrumAnalyzer.fftSize)

@Test func whenTheMusicCutsPeakCapsHoldThenBlinkOutAndBarsCollapseFast() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let hit = band(containing: 1000, .headUnit)
    let top = run(&a, sine(1000), seconds: 1).peaks[hit]
    let style = SpectrumStyle.headUnit
    // Bars empty faster than their usual decay.
    let collapsed = run(&a, silence, seconds: 1 / style.cutDecayPerSecond + 0.05)
    #expect(a.inCut)
    #expect(collapsed.levels.allSatisfy { $0 == 0 })
    // Past the usual hold time a cap would be falling. After a cut it is either still in place or gone.
    let later = run(&a, silence, seconds: style.peakHold + 0.1 - (1 / style.cutDecayPerSecond + 0.05))
    #expect(later.peaks[hit] == top || later.peaks[hit] == 0)
    let gone = run(&a, silence, seconds: style.cutPeakHold)
    #expect(gone.peaks.allSatisfy { $0 == 0 })
    // Music coming back ends the cut.
    _ = run(&a, sine(1000), seconds: 0.2)
    #expect(!a.inCut)
}

@Test func aFadeOutIsNotACut() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    _ = run(&a, sine(1000), seconds: 1)
    // 60 dB down over 3 seconds, then silence.
    let steps = Int(3 / dt)
    for i in 0..<steps {
        let amplitude = Float(pow(10, -3 * Double(i) / Double(steps)))
        _ = a.process(sine(1000, amplitude: amplitude), dt: dt)
    }
    _ = run(&a, silence, seconds: 0.3)
    #expect(!a.inCut)
}

/// A bass note that pulses between loud and 30 dB down, like a kick drum.
func pulsingBass(_ a: inout SpectrumAnalyzer, seconds: Double) -> SpectrumFrame {
    let loud = sine(60), soft = sine(60, amplitude: 0.03)
    var frame = SpectrumFrame.silent(bands: a.style.bands)
    for i in 0..<Int(seconds / dt) { frame = a.process((i / 9) % 2 == 0 ? loud : soft, dt: dt) }
    return frame
}

@Test func theBassTrailStepsRightAtASteadyPaceAndKeepsItsHeight() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let step = SpectrumStyle.headUnit.trailStep
    // A pulsing bass leaves marks at the bass bars' height: high on the kicks and lower between them.
    let before = pulsingBass(&a, seconds: 3).trail
    #expect(before.contains { $0 > 0.75 }, "\(before)")
    #expect(before.contains { $0 > 0.05 && $0 < 0.8 }, "\(before)")
    // The marks move right one band per step and keep their height, even once the music stops.
    let after = run(&a, silence, seconds: step * 10.5).trail
    let shifts = [10, 11].filter { s in (0..<(before.count - 12)).allSatisfy { abs(after[$0 + s] - before[$0]) < 0.001 } }
    #expect(shifts.count == 1, "trail before: \(before)\nafter: \(after)")
    // Silence enters as empty marks, and the last mark scrolls off the right edge.
    let gone = run(&a, silence, seconds: step * Double(SpectrumStyle.headUnit.bands + 2))
    #expect(gone.trail.allSatisfy { $0 == 0 })
}

@Test func aSteadyDroneOrTrebleLeavesNoTrail() {
    var drone = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    #expect(run(&drone, sine(60), seconds: 6).trail.allSatisfy { $0 < 0.05 })
    var treble = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    #expect(run(&treble, sine(8000), seconds: 3).trail.allSatisfy { $0 < 0.05 })
}

@Test func trailMarksDrawOneSegmentOverTheBarsOnlyWhenSwitchedOn() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    let options = DeckOptions(background: .off, trail: true, sideMeters: false)
    grid.update(frame(level: 0.5, peak: 0.8, trail: 0.3), effect: nil, style: style, theme: theme, options: options, dt: dt)
    // Each mark replaces one segment of its bar, at its own height. The peak caps stay.
    let marks = grid.cells.filter { $0.color == theme.trail }
    #expect(marks.count == 32)
    // A mark at 0.3 is the top segment of a bar 0.3 high: the sixth row.
    #expect(marks.allSatisfy { $0.v0 > 0.25 && $0.v0 < 0.3 })
    #expect(grid.cells.filter { $0.color == theme.peak }.count == 32)
    #expect(grid.cells.filter { $0.color == theme.lit }.count == 32 * 9)
    // An empty mark draws nothing, and the switch turns marks off.
    grid = CellGrid()
    grid.update(frame(level: 0.5, peak: 0, trail: 0.01), effect: nil, style: style, theme: theme, options: options, dt: dt)
    #expect(!grid.cells.contains { $0.color == theme.trail })
    grid = CellGrid()
    grid.update(frame(level: 0.5, peak: 0, trail: 0.3), effect: nil, style: style, theme: theme, options: .plain, dt: dt)
    #expect(!grid.cells.contains { $0.color == theme.trail })
}

@Test func everyPresetKeepsItsUnlitGridBelowTheLitThreshold() {
    // Renderers treat alpha 0.3 and up as lit and give it a hot centre.
    #expect(Theme.presets.allSatisfy { $0.ghost.a > 0 && $0.ghost.a < 0.3 })
    #expect(Theme.presets.allSatisfy { $0.meter.count == 3 })
}

@Test func howOftenHasAnOffChoice() {
    var s = EffectSettings.default
    #expect(s.schedule == .occasional)
    s.schedule = nil
    #expect(!s.enabled && s.schedule == nil)
    // Picking a frequency turns effects back on, so there is no second switch to forget.
    s.schedule = .often
    #expect(s.enabled && s.frequency == .often)
}

@Test func anIntroPlaysAtLaunchAndOnSourceChangeUnlessAllAreSwitchedOff() {
    var s = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: []), seed: 1)
    s.handle(.launched)
    #expect(EffectKind.intros.contains(s.step(dt: dt)!.kind))
    var off = EffectScheduler(settings: EffectSettings(enabled: true, frequency: .rare, kinds: [], intros: []), seed: 1)
    off.handle(.sourceChanged)
    #expect(off.step(dt: dt) == nil)
    var one = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: [], intros: [.spiral]), seed: 1)
    one.handle(.launched)
    #expect(one.step(dt: dt)?.kind == .spiral)
}

@Test func introsTakeTurnsAtRandomWithoutRepeating() {
    var s = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: []), seed: 7)
    var played: [EffectKind] = []
    for _ in 0..<12 {
        s.handle(.sourceChanged)
        played.append(s.step(dt: dt)!.kind)
        while s.step(dt: 0.5) != nil {}
    }
    #expect(Set(played) == Set(EffectKind.intros))
    #expect(zip(played, played.dropFirst()).allSatisfy { $0 != $1 })
}

@Test func theSpiralGrowsFromTheMiddleFillsTheFloorAndClearsFromTheMiddle() {
    func lit(at p: Double) -> [(Int, Int)] {
        let e = ActiveEffect(kind: .spiral, progress: p, reversed: false, seed: 1)
        return (0..<32).flatMap { b in (0..<20).compactMap { r in
            EffectPattern.accent(e, band: b, row: r, bands: 32, rows: 20) == .off ? nil : (b, r)
        } }
    }
    let early = lit(at: 0.12), full = lit(at: 0.5), late = lit(at: 0.85)
    #expect(!early.isEmpty && early.count < full.count)
    // Early on only the middle lights. In the middle of the effect the arms reach every edge.
    #expect(early.allSatisfy { abs($0.0 - 16) < 10 })
    #expect(full.contains { $0.0 == 0 } && full.contains { $0.0 == 31 })
    #expect(full.contains { $0.1 == 0 } && full.contains { $0.1 == 19 })
    // Late on, the middle is clear and the edges still show.
    #expect(!late.contains { abs($0.0 - 16) < 3 && abs($0.1 - 10) < 2 })
    #expect(!late.isEmpty)
    #expect(lit(at: 1).isEmpty)
    // Arms, not a solid fill.
    #expect(full.count < 32 * 20 * 3 / 4)
}

@Test func powerOffHidesTheBarsFoldsToALineAndStaysDark() {
    let theme = flatTheme, style = gridStyle
    let options = DeckOptions(background: .off, trail: true, sideMeters: true)
    func cells(at p: Double) -> [LitCell] {
        var grid = CellGrid()
        let e = ActiveEffect(kind: .powerOff, progress: p, reversed: false, seed: 1)
        grid.update(frame(level: 1, peak: 1), effect: e, style: style, theme: theme, options: options, dt: dt)
        return grid.cells
    }
    // The flash lights every band. The side meters go dark with the bars.
    #expect(cells(at: 0.05).count == 32 * 20)
    let line = cells(at: 0.6)
    #expect(!line.isEmpty && Set(line.map(\.v0)).count <= 2)
    #expect(line.allSatisfy { $0.color == theme.peak })
    #expect(cells(at: 0.95).isEmpty)

    var s = EffectScheduler(settings: .default, seed: 1)
    #expect(s.powerOff() == EffectKind.powerOff.duration)
    for _ in 0..<100 { _ = s.step(dt: 0.1) }
    // It holds its dark last frame, and nothing else starts.
    s.start(.wave)
    #expect(s.step(dt: dt)?.kind == .powerOff)
    var none = EffectScheduler(settings: EffectSettings(enabled: true, frequency: .often, kinds: [], powerOff: false), seed: 1)
    #expect(none.powerOff() == 0)
}

@Test func decksSavedWithThePowerOnSwitchKeepTheirChoice() throws {
    for (powerOn, intros) in [(true, Set(EffectKind.intros)), (false, [])] {
        let json = #"{"enabled": true, "frequency": "rare", "kinds": [], "powerOn": \#(powerOn)}"#
        let settings = try JSONDecoder().decode(EffectSettings.self, from: Data(json.utf8))
        #expect(settings.intros == intros)
        #expect(settings.powerOff)
    }
}

@Test func powerOnStepsThroughItsColorsAndEndsClear() {
    func inks(at p: Double) -> Set<EffectInk> {
        let e = ActiveEffect(kind: .powerOn, progress: p, reversed: false, seed: 1)
        return Set((0..<32).flatMap { b in (0..<20).map { r in EffectPattern.accent(e, band: b, row: r, bands: 32, rows: 20) } })
    }
    #expect(inks(at: 0.1) == [.off, .trail])
    #expect(inks(at: 0.45) == [.off, .lit])
    #expect(inks(at: 0.6) == [.lit, .trail])
    #expect(inks(at: 0.8).isSuperset(of: [.off, .accent1, .lit, .trail]))
    #expect(inks(at: 0.95) == [.off])
}

@Test func scenePicturesSitBehindTheBarsAtTheBackOfTheFloor() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    let scene = ActiveEffect(kind: .skyline, progress: 0.5, reversed: false, seed: 1)
    grid.update(frame(level: 0.5, peak: 0), effect: scene, style: style, theme: theme, options: .plain, dt: dt)
    // The bars keep their color. The picture fills in around them, never in the front rows.
    #expect(grid.cells.filter { $0.color == theme.lit }.count == 32 * 10)
    let picture = grid.cells.filter { $0.color == theme.trail }
    #expect(!picture.isEmpty)
    #expect(picture.allSatisfy { Double($0.v0) >= ScenePicture.start - 0.05 })
    // Every scene lights something midway and nothing at its very start.
    for kind in EffectKind.scenes {
        #expect(!litColumns(ActiveEffect(kind: kind, progress: 0.5, reversed: false, seed: 1)).isEmpty, "\(kind)")
        #expect(litColumns(ActiveEffect(kind: kind, progress: 0, reversed: false, seed: 1)).isEmpty, "\(kind)")
    }
    #expect(!EffectSettings.default.kinds.contains { EffectKind.scenes.contains($0) })
}

@Test func sideMetersMakeRoomAndClimbThroughTheirColors() {
    let theme = flatTheme, style = gridStyle
    var grid = CellGrid()
    let options = DeckOptions(background: .off, trail: false, sideMeters: true)
    grid.update(frame(level: 1, peak: 0), effect: nil, style: style, theme: theme, options: options, dt: dt)
    let meters = grid.cells.filter { $0.u1 <= Float(SideMeters.width) + 0.001 || $0.u0 >= 1 - Float(SideMeters.width) - 0.001 }
    #expect(meters.count == 2 * 20)
    #expect(Set(meters.map(\.color)) == Set(theme.meter))
    // The bands move inward, clear of the meters.
    let bars = grid.cells.filter { $0.color == theme.lit }
    #expect(bars.count == 32 * 20)
    #expect(bars.allSatisfy { Double($0.u0) >= SideMeters.inset && Double($0.u1) <= 1 - SideMeters.inset })
    // Labels follow the bands.
    var scene = DeckScene()
    scene.update(layout: DeckConfig.default.layout, orientation: .up, theme: theme, options: options,
                 frame: frame(level: 0, peak: 0), effect: nil, dt: dt)
    guard case .labels(let labels) = scene.items.last?.content else { Issue.record("labels missing"); return }
    #expect(labels.map(\.u) == FrequencyLabels.labels(for: .headUnit).map { SideMeters.squeeze($0.u, inset: SideMeters.inset) })
}

@Test func decksSavedBeforeTheseFeaturesGetTheirDefaults() throws {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DeckConfig.default)) as! [String: Any]
    json.removeValue(forKey: "showTrail")
    json.removeValue(forKey: "showSideMeters")
    json["effects"] = ["enabled": false, "frequency": "often", "kinds": ["wave", "scan"]]
    var layout = json["layout"] as! [[String: Any]]
    var element = layout[0]["element"] as! [String: Any]
    var spectrum = (element["spectrum"] as! [String: Any])["_0"] as! [String: Any]
    for key in ["cutPeakHold", "cutDecayPerSecond", "trailStep"] { spectrum.removeValue(forKey: key) }
    element["spectrum"] = ["_0": spectrum]
    layout[0]["element"] = element
    json["layout"] = layout
    let deck = try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(deck.showTrail && !deck.showSideMeters)
    #expect(deck.effects == EffectSettings(enabled: false, frequency: .often, kinds: [.wave, .scan]))
    #expect(deck.spectrumStyle == .headUnit)
}

// MARK: Settings layout, shared by every platform's settings window and menu bar menu

@Test func everySettingAppearsOnceAndTheMenuOnlyUsesRealSettings() {
    let ids = SettingsLayout.pages(for: .default).flatMap(\.groups).flatMap(\.items).map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(SettingsLayout.pages(for: .default).map(\.id) == SettingsPage.ID.allCases)
    #expect(SettingsLayout.pages(for: .default).allSatisfy { !$0.groups.isEmpty && $0.groups.allSatisfy { !$0.items.isEmpty } })
    for case .setting(let id) in SettingsLayout.trayMenu {
        #expect(SettingsLayout.item(id, in: .default) != nil, "\(id)")
    }
    // The menu bar menu always offers the way back from click-through, and the way into settings.
    #expect(SettingsLayout.trayMenu.contains(.setting(.clickThrough)))
    #expect(SettingsLayout.trayMenu.contains(.openSettings))
}

@Test func everyControlReadsBackWhatItWrites() {
    for item in SettingsLayout.pages(for: .default).flatMap(\.groups).flatMap(\.items) {
        var config = DeckConfig.default
        switch item.control {
        case .toggle(let get, let set):
            let before = get(config)
            set(&config, !before)
            #expect(get(config) == !before, "\(item.title)")
        case .choice(let options):
            #expect(item.control.selectedIndex(in: config) != nil, "\(item.title) has no default")
            for (i, option) in options.enumerated() {
                option.select(&config)
                #expect(item.control.selectedIndex(in: config) == i, "\(item.title): \(option.title)")
                #expect(options.filter { $0.isSelected(config) }.count == 1, "\(item.title): \(option.title)")
            }
        case .slider(let get, let set, let range, _):
            #expect(range.contains(get(config)), "\(item.title)")
            set(&config, range.lowerBound)
            #expect(get(config) == range.lowerBound, "\(item.title)")
        case .button, .platform:
            break
        }
    }
}

@Test func settingsLayoutControlsChangeTheRightThing() {
    var config = DeckConfig.default
    guard case .choice(let schedule) = SettingsLayout.item(.effectSchedule, in: .default)?.control,
          case .toggle(_, let setScene) = SettingsLayout.item(.effect(.sunset), in: .default)?.control,
          case .slider(_, let setGlow, _, _) = SettingsLayout.item(.glow, in: .default)?.control,
          case .button(let reset) = SettingsLayout.item(.resetLook, in: .default)?.control else {
        Issue.record("missing controls"); return
    }
    schedule[0].select(&config)
    #expect(!config.effects.enabled)
    setScene(&config, true)
    #expect(config.effects.kinds.contains(.sunset))
    // Look sliders tune the current theme only.
    setGlow(&config, 0.5)
    #expect(config.lookAdjustments == [config.theme.name: LookAdjustment(glow: 0.5, afterglow: 1, scanlines: 1)])
    reset(&config)
    #expect(config.lookAdjustments.isEmpty)
}

// MARK: Platform rules shared by the Mac and Windows shells

@Test func aChosenAppThatIsntPlayingFallsBackToSystemAudio() {
    let spotify = BundleID("spotify")
    let (gone, goneState) = CaptureTarget<Int>.resolve(.app(spotify)) { _ in nil }
    #expect(gone == .system)
    #expect(goneState == .sourceGone(spotify))
    let (found, foundState) = CaptureTarget<Int>.resolve(.app(spotify)) { _ in 42 }
    #expect(found == .app(42))
    #expect(foundState == .running(.app(spotify)))
    #expect(CaptureTarget<Int>.resolve(.system) { _ in 1 }.target == .system)
}

@Test func statusTextNamesTheAppAndSaysWhenTheDeckIsntListening() {
    let id = BundleID("spotify")
    #expect(CaptureState.running(.app(id)).statusText(needsAudio: true) { _ in "Spotify" } == "Listening to Spotify")
    #expect(CaptureState.sourceGone(id).statusText(needsAudio: true) { _ in "Spotify" } == "Spotify is closed. Showing all audio.")
    #expect(CaptureState.running(.system).statusText(needsAudio: false) { $0.raw } == "Deck hidden. Not listening.")
}

@Test func resizingAndTurningKeepTheWindowsCentre() {
    let f = WindowFrame(x: 100, y: 100, width: 600, height: 200)
    #expect(f.resized(width: 400, height: 100) == WindowFrame(x: 200, y: 150, width: 400, height: 100))
    #expect(f.axesSwapped == WindowFrame(x: 300, y: -100, width: 200, height: 600))
    let screen = WindowFrame(x: 0, y: 0, width: 1000, height: 800)
    #expect(f.axesSwapped.fitted(in: screen) == WindowFrame(x: 300, y: 0, width: 200, height: 600))
}

@Test func aNewDeckOpensNearTheBottomWhicheverWayYGrows() {
    let screen = WindowFrame(x: 0, y: 0, width: 1000, height: 800)
    #expect(WindowFrame.initial(orientation: .up, visible: screen, yUp: true) == WindowFrame(x: 200, y: 80, width: 600, height: 200))
    #expect(WindowFrame.initial(orientation: .up, visible: screen, yUp: false) == WindowFrame(x: 200, y: 520, width: 600, height: 200))
    #expect(WindowFrame.initial(orientation: .left, visible: screen, yUp: false) == WindowFrame(x: 780, y: 100, width: 200, height: 600))
}

@Test func aWindowNearAPresetSizeMatchesIt() {
    #expect(DeckSize.matching(width: 610, height: 190, orientation: .up) == .medium)
    #expect(DeckSize.matching(width: 200, height: 600, orientation: .right) == .medium)
    #expect(DeckSize.matching(width: 700, height: 250, orientation: .up) == nil)
    #expect(DeckSize.matching(width: 1440, height: 480, orientation: .up) == .extraLarge)
    #expect(DeckSize.extraLarge.displayName == "Extra Large")
}

@Test func menuStepsCoverTheSliderInAFewWholeSteps() {
    #expect(SettingControl.menuSteps(range: 0.3...1, step: 0.05).count <= 9)
    let opacity = SettingControl.menuSteps(range: 0.3...1, step: 0.05)
    #expect(opacity.first == 0.3 && opacity.last == 1)
    let glow = SettingControl.menuSteps(range: 0...2, step: 0.05)
    #expect(glow.contains { abs($0 - 1) < 1e-9 })
    #expect(glow.count <= 9 && glow.last == 2)
}

@Test func biggerDecksShowAFinerGrid() {
    let style = SpectrumStyle.headUnit
    func fitted(_ size: DeckSize, _ orientation: Orientation = .up) -> SpectrumStyle {
        var deck = DeckConfig.default
        deck.orientation = orientation
        let (w, h) = size.dimensions(for: orientation)
        deck.frame = WindowFrame(x: 0, y: 0, width: w, height: h)
        return deck.drawnSpectrumStyle
    }
    // Medium and smaller draw the style as designed. A deck that was never moved opens at Medium.
    #expect(fitted(.small) == style)
    #expect(fitted(.medium) == style)
    #expect(DeckConfig.default.drawnSpectrumStyle == style)
    // Larger decks get more and slightly bigger segments, not only bigger ones.
    #expect((fitted(.large).bands, fitted(.large).rows) == (style.bands * 3 / 2, style.rows * 3 / 2))
    #expect((fitted(.extraLarge).bands, fitted(.extraLarge).rows) == (style.bands * 2, style.rows * 2))
    #expect(1020 / Double(style.bands * 3 / 2) > 600 / Double(style.bands))
    // Turned on its side, the deck's height runs across the bands.
    #expect(fitted(.extraLarge, .right).bands == style.bands * 2)
    // A wide, short deck steps up the bands only.
    #expect(style.fitted(across: 2, up: 1).rows == style.rows)
}

@Test func theTrailCrossesTheFloorInTheSameTimeOnAFinerGrid() {
    let style = SpectrumStyle.headUnit, fine = style.fitted(across: 2, up: 2)
    #expect(abs(Double(fine.bands) * fine.trailStep - Double(style.bands) * style.trailStep) < 1e-9)
}

@Test func fittingTheGridKeepsTheSavedLayout() {
    var deck = DeckConfig.default
    deck.frame = WindowFrame(x: 0, y: 0, width: 1440, height: 480)
    #expect(deck.spectrumStyle == .headUnit)
    #expect(deck.drawnLayout.map(\.rect) == deck.layout.map(\.rect))
    #expect(deck.drawnLayout.contains { $0.element == .spectrum(deck.drawnSpectrumStyle) })
}

@Test func bassBandsNarrowerThanABinStillDifferFromTheirNeighbours() {
    var style = SpectrumStyle.headUnit
    style.bands = 64
    // Fine enough that whole segments don't hide the difference.
    style.rows = 100_000
    let centres = SpectrumAnalyzer.bandCentres(style: style, sampleRate: rate, fftSize: SpectrumAnalyzer.fftSize)
    let narrow = centres.prefix { $0 != nil }.map { $0! }
    #expect(narrow.count > 4)
    #expect(zip(narrow, narrow.dropFirst()).allSatisfy { $0 < $1 })
    var a = SpectrumAnalyzer(style: style, sampleRate: rate)
    let levels = run(&a, sine(55, amplitude: 0.05), seconds: 0.5).levels
    // The bands around the tone, all within a couple of bins of it, each read their own level.
    let near = levels.prefix(8)
    #expect(near.allSatisfy { $0 > 0 })
    #expect(zip(near, near.dropFirst()).allSatisfy { $0 != $1 })
}

@Test func headUnitGlowStartsAt70PercentAndResetReturnsThere() {
    var deck = DeckConfig.default
    #expect(deck.theme.name == "Head Unit")
    #expect(deck.lookAdjustment.glow == 0.7)
    #expect(deck.displayTheme.glow == Theme.presets[0].glow * 0.7)
    #expect(deck.lookAdjustments.isEmpty)
    // A saved tweak keeps its value. Moving back to the default saves nothing.
    deck.lookAdjustment.glow = 0.6
    #expect(deck.lookAdjustments[deck.theme.name]?.glow == 0.6)
    deck.lookAdjustment.glow = 0.7
    #expect(deck.lookAdjustments.isEmpty)
    // Moving the slider to 100% is a tweak now, and is kept.
    deck.lookAdjustment.glow = 1
    #expect(deck.lookAdjustment.glow == 1)
    guard case .button(let reset) = SettingsLayout.item(.resetLook, in: .default)?.control else { Issue.record("no reset"); return }
    reset(&deck)
    #expect(deck.lookAdjustment.glow == 0.7)
    // Other themes start at 100%.
    deck.theme = Theme.presets[1]
    #expect(deck.lookAdjustment == .none)
}

// MARK: Following the music

/// Kicks on 60 Hz every `period` seconds over noise at `noise` amplitude. Each kick lasts a third of the period.
func kicks(_ a: inout SpectrumAnalyzer, seconds: Double, period: Double = 0.5, noise: Float = 0, seed: UInt64 = 1) -> [SpectrumFrame] {
    var rng = SplitMix64(seed: seed)
    let kick = sine(60)
    return (0..<Int(seconds / dt)).map { i in
        let t = Double(i) * dt
        let on = t.truncatingRemainder(dividingBy: period) < period / 3
        let samples = (0..<SpectrumAnalyzer.fftSize).map { j -> Float in
            let n = noise > 0 ? noise * (Float(rng.next() % 2001) / 1000 - 1) : 0
            return (on ? kick[j] : 0.02 * kick[j]) + n
        }
        return a.process(samples, dt: dt)
    }
}

@Test func eachKickIsOneBeatAndASteadyToneIsNone() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let frames = kicks(&a, seconds: 5, period: 0.5)
    #expect((9...11).contains(frames.filter(\.beat).count))
    var steady = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    _ = run(&steady, sine(60), seconds: 1)
    #expect(!(0..<120).contains { _ in steady.process(sine(60), dt: dt).beat })
    // Treble hits aren't beats.
    var treble = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let hits = (0..<300).map { i in treble.process(i % 30 < 10 ? sine(5000) : sine(5000, amplitude: 0.01), dt: dt) }
    #expect(!hits.contains { $0.beat })
}

@Test func aDropIsTheMixJumpingUpAfterAQuieterStretch() {
    var a = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    let quiet = kicks(&a, seconds: 10, noise: 0.003)
    let loud = kicks(&a, seconds: 4, noise: 0.3)
    #expect(!quiet.contains { $0.drop })
    #expect(loud.filter(\.drop).count == 1)
    #expect(loud.prefix(90).contains { $0.drop })
    // Music that starts from silence has nothing to drop from.
    var fresh = SpectrumAnalyzer(style: .headUnit, sampleRate: rate)
    #expect(!kicks(&fresh, seconds: 4, noise: 0.3).contains { $0.drop })
}

@Test func dueEffectsWaitForABeatAndADropBringsOneInEarly() {
    func music(beat: Bool = false, drop: Bool = false) -> SpectrumFrame {
        SpectrumFrame(levels: [0.6, 0.5], peaks: [0.6, 0.5], beat: beat, drop: drop)
    }
    let settings = EffectSettings(enabled: true, frequency: .often, kinds: [.scan])
    // With music and no beat, a due effect holds off for a while, then starts anyway.
    var s = EffectScheduler(settings: settings, seed: 3)
    var first: Double?
    for i in 0..<Int(40 / dt) where s.step(dt: dt, audio: music()) != nil { first = Double(i) * dt; break }
    #expect(first != nil)
    var t = EffectScheduler(settings: settings, seed: 3)
    var plain: Double?
    for i in 0..<Int(40 / dt) where t.step(dt: dt) != nil { plain = Double(i) * dt; break }
    #expect(abs(first! - plain! - EffectScheduler.beatWait) < 0.05)
    // A beat once it's due starts it on that beat.
    var b = EffectScheduler(settings: settings, seed: 3)
    var started = false
    for i in 0..<Int(40 / dt) {
        let onBeat = Double(i) * dt > plain! + 1 && i % 30 == 0
        if b.step(dt: dt, audio: music(beat: onBeat)) != nil { started = onBeat; break }
    }
    #expect(started)
    // A drop brings one in early, once half the usual gap has passed, but not before.
    var d = EffectScheduler(settings: settings, seed: 3)
    #expect(d.step(dt: dt, audio: music(beat: true, drop: true)) == nil)
    for _ in 0..<Int(EffectFrequency.often.meanInterval / 2 / dt) { _ = d.step(dt: dt, audio: music()) }
    #expect(d.step(dt: dt, audio: music(beat: true, drop: true)) != nil || plain! < EffectFrequency.often.meanInterval / 2)
    // Switched off, beats change nothing.
    var off = EffectScheduler(settings: EffectSettings(enabled: true, frequency: .often, kinds: [.scan], followsMusic: false), seed: 3)
    var offStart: Double?
    for i in 0..<Int(40 / dt) where off.step(dt: dt, audio: music()) != nil { offStart = Double(i) * dt; break }
    #expect(offStart == plain)
}

// MARK: Text, the clock and demo mode

@Test func theSegmentFontSpellsInDotsAndSkipsWhatItLacks() {
    let a = SegmentFont.columns("A")
    #expect(a.count == 5)
    // A's crossbar is its fifth row: every column has a dot there.
    #expect(a.allSatisfy { $0 & (1 << 4) != 0 })
    // Lower case, accents and runs of spaces fold into what the font has. Unknown characters drop out.
    #expect(SegmentFont.columns("café") == SegmentFont.columns("CAFE"))
    #expect(SegmentFont.columns("A  B") == SegmentFont.columns("A B"))
    #expect(SegmentFont.columns(" A ") == a)
    #expect(SegmentFont.columns("東京").isEmpty)
    // Letters are five dots wide with a gap. Punctuation keeps only its dots.
    #expect(SegmentFont.columns("AB").count == 11)
    #expect(SegmentFont.columns(":").count == 2)
}

@Test func theClockReadsInEitherStyleAndFitsAMediumDeck() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let morning = Date(timeIntervalSince1970: 9 * 3600 + 5 * 60), evening = Date(timeIntervalSince1970: 21 * 3600 + 45 * 60)
    #expect(ClockStyle.twelveHour.text(for: morning, calendar: calendar) == "9:05")
    #expect(ClockStyle.twelveHour.text(for: evening, calendar: calendar) == "9:45")
    #expect(ClockStyle.twentyFourHour.text(for: morning, calendar: calendar) == "09:05")
    #expect(ClockStyle.twentyFourHour.text(for: evening, calendar: calendar) == "21:45")
    #expect(ClockStyle.twelveHour.text(for: Date(timeIntervalSince1970: 0), calendar: calendar) == "12:00")
    // The widest time fits across 32 bands, centred, and lights cells.
    #expect(SegmentFont.columns("00:00").count <= 32)
    let e = ActiveEffect(kind: .clock, progress: 0, reversed: true, seed: 1, text: "12:45")
    let lit = (0..<32).flatMap { b in (0..<20).compactMap { r in
        EffectPattern.accent(e, band: b, row: r, bands: 32, rows: 20) == .off ? nil : b } }
    #expect(lit.min()! >= 3 && lit.max()! <= 28)
    // Reading the same whichever way effects travel.
    let forward = ActiveEffect(kind: .clock, progress: 0, reversed: false, seed: 1, text: "12:45")
    #expect(litColumns(forward) == litColumns(e))
}

func quiet() -> SpectrumFrame { .silent(bands: 32) }
func playing() -> SpectrumFrame { SpectrumFrame(levels: [0.6, 0.5], peaks: [0.6, 0.5]) }

@Test func theClockShowsInSilenceAndMusicEndsIt() {
    let noon = Date(timeIntervalSince1970: 12 * 3600)
    var s = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: [], clock: .twentyFourHour), seed: 1)
    for _ in 0..<Int(3 / dt) { #expect(s.step(dt: dt, audio: quiet(), now: noon) == nil) }
    for _ in 0..<Int(2 / dt) { _ = s.step(dt: dt, audio: quiet(), now: noon) }
    let clock = s.step(dt: dt, audio: quiet(), now: noon)
    #expect(clock?.kind == .clock && clock?.text == ClockStyle.twentyFourHour.text(for: noon))
    // It keeps time.
    #expect(s.step(dt: dt, audio: quiet(), now: noon + 60)?.text == ClockStyle.twentyFourHour.text(for: noon + 60))
    #expect(s.step(dt: dt, audio: playing(), now: noon) == nil)
    // Off, silence stays dark.
    var off = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: [], clock: .off), seed: 1)
    #expect(!(0..<Int(10 / dt)).contains { _ in off.step(dt: dt, audio: quiet()) != nil })
}

@Test func demoModeCyclesEffectsWithTheClockBetweenUntilTheMusicReturns() {
    let settings = EffectSettings(enabled: false, frequency: .rare, kinds: [], clock: .twelveHour, demo: .halfMinute)
    var s = EffectScheduler(settings: settings, seed: 5)
    var kinds: [EffectKind] = []
    var last: EffectKind?
    for _ in 0..<Int(120 / dt) {
        let kind = s.step(dt: dt, audio: quiet())?.kind
        if let kind, kind != last { kinds.append(kind) }
        last = kind
    }
    // The clock first, then effects in turn, each followed by the clock.
    #expect(kinds.first == .clock)
    let shows = kinds.filter { $0 != .clock }
    #expect(shows.count >= 6)
    #expect(Set(shows).isSubset(of: Set(EffectKind.demo)))
    #expect(zip(shows, shows.dropFirst()).allSatisfy { $0 != $1 })
    #expect(zip(kinds, kinds.dropFirst()).allSatisfy { $0 == .clock || $1 == .clock })
    // Music cuts the show short.
    while s.step(dt: dt, audio: quiet())?.kind == .clock {}
    #expect(s.step(dt: dt, audio: playing()) == nil)
}

@Test func aNewTrackTitleScrollsOnceAfterTheCurrentEffect() {
    var s = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: []), seed: 1)
    s.start(.scan)
    s.handle(.trackChanged("Midnight City"))
    #expect(s.step(dt: dt, audio: playing())?.kind == .scan)
    while s.step(dt: dt, audio: playing())?.kind == .scan {}
    let title = s.active
    #expect(title?.kind == .title && title?.text == "Midnight City")
    // Longer titles take longer to cross.
    #expect(title!.duration > ActiveEffect(kind: .title, progress: 0, reversed: false, seed: 1, text: "Hi").duration)
    // It scrolls in from the right and out past the left.
    let early = litColumns(ActiveEffect(kind: .title, progress: 0.05, reversed: false, seed: 1, text: "Midnight City"))
    let late = litColumns(ActiveEffect(kind: .title, progress: 0.95, reversed: false, seed: 1, text: "Midnight City"))
    #expect(early.min()! > 20 && late.max()! < 12)
    // The same title again, or one the font can't draw, shows nothing. Switched off, none show.
    _ = runScheduler(&s, seconds: 20)
    s.handle(.trackChanged("Midnight City"))
    s.handle(.trackChanged("東京"))
    #expect(s.step(dt: dt, audio: playing()) == nil)
    var off = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: [], trackTitles: false), seed: 1)
    off.handle(.trackChanged("Midnight City"))
    #expect(off.step(dt: dt, audio: playing()) == nil)
}

@Test func titlesShowForAllAudioOrForTheAppBeingListenedTo() {
    let spotifyMac = NowPlaying(title: "Song", player: "com.spotify.client")
    #expect(spotifyMac.matches(.system))
    #expect(spotifyMac.matches(.app(BundleID("com.spotify.client"))))
    #expect(!spotifyMac.matches(.app(BundleID("com.apple.Music"))))
    let spotifyWindows = NowPlaying(title: "Song", player: "Spotify.exe")
    #expect(spotifyWindows.matches(.app(BundleID("spotify.exe"))))
    #expect(!spotifyWindows.matches(.app(BundleID("firefox.exe"))))
    #expect(!NowPlaying(title: "Song", player: "").matches(.app(BundleID("spotify.exe"))))
}

// MARK: Bar gradient and background

@Test func everyThemeFadesFromItsBaseColorAtTheFrontRowUpward() {
    let rows = 16
    for theme in Theme.presets {
        let colors = (0..<rows).map { theme.shaded(theme.lit, row: $0, rows: rows) }
        #expect(colors.first == theme.lit)
        #expect(colors.last == theme.litTop)
        // Lighter at every step up.
        let light = colors.map { $0.r + $0.g + $0.b }
        #expect(zip(light, light.dropFirst()).allSatisfy { $0 <= $1 }, "\(theme.name)")
    }
    // A color with no top color of its own, such as an imported theme's or the trail, fades toward white.
    let trail = Theme.presets[0].trail, top = Theme.presets[0].shaded(trail, row: rows - 1, rows: rows)
    #expect(top.g > trail.g && top.b > trail.b && top.a == trail.a)
    // The gradient follows saturation too.
    #expect(Theme.presets[0].adjusted(LookAdjustment(glow: 1, afterglow: 1, scanlines: 1, saturation: 0)).litTop
            != Theme.presets[0].litTop)
}

@Test func theGradientShadesBarsTrailAndEffectsRowByRowAndSwitchesOff() {
    let theme = Theme.presets[0], style = gridStyle
    let shaded = DeckOptions(background: .off, trail: true, sideMeters: false, gradient: true)
    var grid = CellGrid()
    grid.update(frame(level: 1, peak: 1), effect: nil, style: style, theme: theme, options: shaded, dt: dt)
    // One flat color per row: the front row in the base color, rising rows lighter.
    let byRow = Dictionary(grouping: grid.cells) { $0.v0 }
    #expect(byRow.values.allSatisfy { Set($0.map(\.color)).count == 1 })
    #expect(Set(grid.cells.map(\.color)).count > 10)
    #expect(grid.cells.contains { $0.color == theme.lit })
    // Effects take the gradient too.
    let wave = ActiveEffect(kind: .wave, progress: 0.5, reversed: false, seed: 1)
    var effectGrid = CellGrid()
    effectGrid.update(frame(level: 0, peak: 0), effect: wave, style: style, theme: theme, options: shaded, dt: dt)
    let accents = Set(effectGrid.cells.map(\.color)).subtracting(theme.accents)
    #expect(!accents.isEmpty)
    // Off, every bar segment is the base color.
    grid = CellGrid()
    grid.update(frame(level: 0.5, peak: 0), effect: nil, style: style, theme: theme, options: .plain, dt: dt)
    #expect(grid.cells.allSatisfy { $0.color == theme.lit })
    #expect(DeckConfig.default.gradient)
}

@Test func backgroundIsOffUnlitCellsOrPanelAndTheOldSwitchMapsToPanel() throws {
    var deck = DeckConfig.default
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(deck)) as! [String: Any]
    json.removeValue(forKey: "background")
    json["showBackground"] = true
    #expect(try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: json)).background == .panel)
    json["showBackground"] = false
    #expect(try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: json)).background == .off)
    // The unlit grid draws with either background, and only the panel needs the renderer's glass.
    deck.background = .grid
    #expect(deck.options.showsGrid)
    var grid = CellGrid()
    grid.update(frame(level: 0, peak: 0), effect: nil, style: .headUnit, theme: flatTheme, options: deck.options, dt: dt)
    #expect(grid.cells.count == SpectrumStyle.headUnit.bands * SpectrumStyle.headUnit.rows)
    guard case .choice(let options) = SettingsLayout.item(.background, in: deck)?.control else { Issue.record("no choice"); return }
    #expect(options.map(\.title) == ["Off", "Unlit Cells", "Panel"])
}
