import Foundation

/// Accent animations that pass across the display now and then, like the demo sweeps on old head units.
public enum EffectKind: String, Hashable, Codable, Sendable, CaseIterable {
    /// Bars rise and fall in a wave that travels across the deck.
    case wave
    /// A bright column that sweeps across with a fading trail.
    case scan
    /// Random cells twinkle on and off.
    case sparkle
    /// Rings expand outward from the bottom center.
    case ripple
    /// The start-up show: pulsing columns, the floor filling in two colors, then stripes clearing it front to back.
    case powerOn
    /// Two arms spin out from the middle of the floor until they fill it, then clear from the middle out.
    case spiral
    /// The goodbye: the floor flashes, folds to one line across the middle, and that shrinks to a point.
    /// It hides the bars while it plays.
    case powerOff
    /// "FACEPLATE" scrolls across the floor in dot-matrix letters, hiding the bars as it passes.
    case logo
    /// The time, while nothing plays. It hides the bars and lasts until the music returns.
    case clock
    /// A new track's title scrolls across once, hiding the bars.
    case title
    /// Scene pictures: a picture in the trail color fills the back of the floor while the bars play in front.
    case skyline, mountains, sunset
    /// A scene picture the user imported. `ActiveEffect.picture` holds it.
    case picture

    public var displayName: String {
        switch self {
        case .wave: "Wave"
        case .scan: "Scanner"
        case .sparkle: "Sparkle"
        case .ripple: "Ripple"
        case .powerOn: "Power On"
        case .spiral: "Spiral"
        case .powerOff: "Power Off"
        case .logo: "Logo"
        case .clock: "Clock"
        case .title: "Track Title"
        case .skyline: "Skyline"
        case .mountains: "Mountains"
        case .sunset: "Sunset"
        case .picture: "Imported Picture"
        }
    }

    /// Seconds from start to finish.
    public var duration: Double {
        switch self {
        case .wave: 3.0
        case .scan: 1.6
        case .sparkle: 2.5
        case .ripple: 2.2
        case .powerOn: 4.0
        case .spiral: 2.8
        case .powerOff: 1.1
        case .logo: SegmentText.scrollTime(columns: SegmentText.logo.count)
        case .clock: .infinity
        // Each title sets its own, from its length.
        case .title: SegmentText.scrollTime(columns: 0)
        case .skyline, .mountains, .sunset, .picture: 7.0
        }
    }

    /// The bars stay in front of a scene picture. Every other effect draws over the bars.
    public var drawsBehindAudio: Bool { ScenePicture.of(self) != nil || self == .picture }

    /// Cells the effect leaves dark show nothing, not the bars underneath.
    public var hidesAudio: Bool { [.powerOff, .logo, .clock, .title].contains(self) }

    /// Text in segments. Segments switch off at once while it plays: afterglow would smear moving letters.
    public var isText: Bool { [.logo, .clock, .title].contains(self) }

    /// The built-in ones "Play Now" offers. The clock and track titles need text the deck supplies, and an
    /// imported picture its picture: `EffectSettings.playable` adds those.
    public static let playable: [EffectKind] = allCases.filter { ![.clock, .title, .picture].contains($0) }

    public static let sweeps: [EffectKind] = [.wave, .scan, .sparkle, .ripple]
    /// One of these, picked at random, plays when the deck starts and when its source changes.
    public static let intros: [EffectKind] = [.powerOn, .spiral, .logo]
    public static let scenes: [EffectKind] = [.skyline, .mountains, .sunset]
    /// What demo mode cycles through.
    public static let demo: [EffectKind] = sweeps + scenes + intros
}

/// The colors an effect can light a segment in.
public enum EffectInk: Hashable, Sendable {
    case off, accent1, accent2
    /// The theme's bar color.
    case lit
    /// The theme's peak cap color.
    case peak
    /// The theme's trail color.
    case trail
}

/// Things that happen to a deck, which can start an effect.
public enum DeckEvent: Sendable {
    case launched
    case sourceChanged
    /// The player started a new track, with this title.
    case trackChanged(String)
}

public enum EffectFrequency: String, Hashable, Codable, Sendable, CaseIterable {
    case rare, occasional, often

    /// The average gap between effects, in seconds. Each actual gap is random, from half to one and a half times this.
    public var meanInterval: Double {
        switch self {
        case .rare: 120
        case .occasional: 45
        case .often: 15
        }
    }

    public var displayName: String {
        switch self {
        case .rare: "Rarely (about every 2 min)"
        case .occasional: "Occasionally (about every 45 s)"
        case .often: "Often (about every 15 s)"
        }
    }
}

public struct EffectSettings: Hashable, Codable, Sendable {
    public var enabled: Bool
    public var frequency: EffectFrequency
    /// Which kinds may play at random. An empty set plays nothing.
    public var kinds: Set<EffectKind>
    /// The intros that may play when the deck starts and when the audio source changes, one at random.
    /// An empty set plays none.
    public var intros: Set<EffectKind>
    /// Plays the power-off animation when Faceplate quits.
    public var powerOff: Bool
    /// Random effects wait for a beat to start on, and a drop in the music brings one in early.
    public var followsMusic: Bool
    /// The clock that shows while nothing plays.
    public var clock: ClockStyle
    /// A new track's title scrolls across the deck.
    public var trackTitles: Bool
    /// After this long in silence, the deck cycles through its effects.
    public var demo: DemoDelay
    /// Scene pictures the user imported, in the order they arrived. They play like the built-in ones.
    public var pictures: [ScenePicture]
    /// Imported pictures, by name, that the user switched off. A new import starts on.
    public var picturesOff: Set<String>

    public init(enabled: Bool, frequency: EffectFrequency, kinds: Set<EffectKind>,
                intros: Set<EffectKind> = Set(EffectKind.intros), powerOff: Bool = true, followsMusic: Bool = true,
                clock: ClockStyle = .systemDefault, trackTitles: Bool = true, demo: DemoDelay = .twoMinutes,
                pictures: [ScenePicture] = [], picturesOff: Set<String> = []) {
        (self.enabled, self.frequency, self.kinds, self.intros) = (enabled, frequency, kinds, intros)
        (self.powerOff, self.followsMusic, self.clock, self.trackTitles, self.demo) = (powerOff, followsMusic, clock, trackTitles, demo)
        (self.pictures, self.picturesOff) = (pictures, picturesOff)
    }

    /// The imported pictures that may play.
    public var enabledPictures: [ScenePicture] { pictures.filter { !picturesOff.contains($0.name) } }

    /// What may play at random: the chosen built-in kinds and the imported pictures left on.
    public var randomPool: [PlayableEffect] {
        EffectKind.allCases.filter(kinds.contains).map(PlayableEffect.kind) + enabledPictures.map(PlayableEffect.picture)
    }

    /// What "Play Now" offers: every built-in effect that needs nothing from the deck, then each imported picture.
    public var playable: [PlayableEffect] {
        EffectKind.playable.map(PlayableEffect.kind) + pictures.map(PlayableEffect.picture)
    }

    /// Scene pictures are left out until the user picks them.
    public static let `default` = EffectSettings(enabled: true, frequency: .occasional, kinds: Set(EffectKind.sweeps))

    /// How often random effects play, or nil for never. One choice, so picking a frequency also turns them on.
    public var schedule: EffectFrequency? {
        get { enabled ? frequency : nil }
        set {
            enabled = newValue != nil
            if let newValue { frequency = newValue }
        }
    }
}

extension EffectSettings {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = EffectSettings.default
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        frequency = try c.decodeIfPresent(EffectFrequency.self, forKey: .frequency) ?? d.frequency
        kinds = try c.decodeIfPresent(Set<EffectKind>.self, forKey: .kinds) ?? d.kinds
        // Before there was a choice of intros, one switch turned the power-on animation on or off.
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        let powerOn = try legacy.decodeIfPresent(Bool.self, forKey: .powerOn) ?? true
        intros = try c.decodeIfPresent(Set<EffectKind>.self, forKey: .intros) ?? (powerOn ? d.intros : [])
        powerOff = try c.decodeIfPresent(Bool.self, forKey: .powerOff) ?? d.powerOff
        followsMusic = try c.decodeIfPresent(Bool.self, forKey: .followsMusic) ?? d.followsMusic
        clock = try c.decodeIfPresent(ClockStyle.self, forKey: .clock) ?? d.clock
        trackTitles = try c.decodeIfPresent(Bool.self, forKey: .trackTitles) ?? d.trackTitles
        demo = try c.decodeIfPresent(DemoDelay.self, forKey: .demo) ?? d.demo
        pictures = try c.decodeIfPresent([ScenePicture].self, forKey: .pictures) ?? d.pictures
        picturesOff = try c.decodeIfPresent(Set<String>.self, forKey: .picturesOff) ?? d.picturesOff
    }

    private enum LegacyKeys: String, CodingKey { case powerOn }
}

/// An effect someone can start: a built-in kind, or an imported scene picture.
public enum PlayableEffect: Hashable, Sendable {
    case kind(EffectKind)
    case picture(ScenePicture)

    public var displayName: String {
        switch self {
        case .kind(let kind): kind.displayName
        case .picture(let picture): picture.name
        }
    }
}

/// One effect in progress.
public struct ActiveEffect: Hashable, Sendable {
    public var kind: EffectKind
    /// 0 at the start, 1 at the end.
    public var progress: Double
    /// Travels right to left instead of left to right.
    public var reversed: Bool
    /// Fixes the random choices, such as which cells sparkle, for the whole effect.
    public var seed: UInt64
    /// What a clock or title shows.
    public private(set) var text: String?
    /// `text` in the segment font, worked out once.
    public private(set) var columns: [UInt8]
    /// What an imported picture effect shows.
    public private(set) var picture: ScenePicture?
    /// The clock's change in progress, from 0 to 1, where 1 is settled. With `previousColumns`, the digits
    /// that changed roll up like an odometer. Without, the time decodes in from flickering dots.
    public internal(set) var transition: Double = 1
    /// What the clock showed before its latest change.
    public internal(set) var previousColumns: [UInt8]?
    /// Seconds from start to finish. A title's depends on its length.
    public let duration: Double

    public init(kind: EffectKind, progress: Double, reversed: Bool, seed: UInt64, text: String? = nil,
                picture: ScenePicture? = nil) {
        (self.kind, self.progress, self.reversed, self.seed, self.text) = (kind, progress, reversed, seed, text)
        self.picture = picture
        columns = text.map(SegmentFont.columns) ?? []
        duration = kind == .title ? SegmentText.scrollTime(columns: columns.count) : kind.duration
    }
}

/// A small seeded generator, so tests can replay exact sequences.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Decides when effects start. Pure: the caller passes elapsed time.
public struct EffectScheduler: Sendable {
    public var settings: EffectSettings {
        didSet { if settings != oldValue { untilNext = nextGap() } }
    }
    public private(set) var active: ActiveEffect?
    private var rng: SplitMix64
    private var untilNext: Double = 0
    /// The last intro played, so the next one differs when there is a choice.
    private var lastIntro: EffectKind?
    /// Powering off: the last frame stays dark until the app quits.
    private var poweredOff = false

    public init(settings: EffectSettings, seed: UInt64) {
        self.settings = settings
        rng = SplitMix64(seed: seed)
        untilNext = nextGap()
    }

    /// Advances time and returns the effect to draw this frame, if any. `audio` is this frame's analysis,
    /// which lets effects follow the music and the clock show in silence. `now` sets the clock.
    public mutating func step(dt: Double, audio: SpectrumFrame? = nil, now: Date = Date()) -> ActiveEffect? {
        let silent = audio?.isSilent ?? false
        silentFor = silent ? silentFor + dt : 0
        // Music ends the clock and demo mode at once.
        if !silent, idleShow { active = nil }
        advance(dt: dt, now: now)
        if let title = pendingTitle, active == nil || idleShow {
            pendingTitle = nil
            begin(.title, text: title)
            return active
        }
        if silent { stepIdle(dt: dt, now: now) }
        let pool = settings.randomPool
        guard active == nil, settings.enabled, !pool.isEmpty else { return active }
        untilNext -= dt
        sinceLast += dt
        let music = settings.followsMusic ? audio.flatMap { $0.isSilent ? nil : $0 } : nil
        if let music {
            // A drop brings an effect in early, once at least half the usual gap has passed.
            let dropDue = music.drop && sinceLast >= settings.frequency.meanInterval / 2
            // A due effect waits for the next beat, but not for long.
            let due = untilNext <= 0 && (music.beat || untilNext <= -Self.beatWait)
            if dropDue || due { start(pool.randomElement(using: &rng)!) }
        } else if untilNext <= 0 {
            start(pool.randomElement(using: &rng)!)
        }
        return active
    }

    private mutating func advance(dt: Double, now: Date) {
        guard var effect = active else { return }
        if effect.kind == .clock {
            let text = settings.clock.text(for: now)
            if settings.clock == .off {
                active = nil
            } else if text != effect.text {
                // A new minute: the changed digits roll over from the ones before.
                var next = ActiveEffect(kind: .clock, progress: 0, reversed: effect.reversed, seed: effect.seed, text: text)
                next.previousColumns = effect.columns
                next.transition = 0
                active = next
            } else if effect.transition < 1 {
                let time = effect.previousColumns == nil ? ClockTransition.decodeTime : ClockTransition.rollTime
                effect.transition = min(1, effect.transition + dt / time)
                active = effect
            }
            return
        }
        effect.progress += dt / effect.duration
        if poweredOff { effect.progress = min(1, effect.progress) }
        active = effect.progress < 1 || poweredOff ? effect : nil
    }

    /// In silence: the clock, and once demo mode is due, an effect now and then with the clock between.
    private mutating func stepIdle(dt: Double, now: Date) {
        untilDemo -= dt
        guard active == nil || active?.kind == .clock else { return }
        if let delay = settings.demo.seconds, silentFor >= delay, untilDemo <= 0 {
            var choices = EffectKind.demo.map(PlayableEffect.kind) + settings.enabledPictures.map(PlayableEffect.picture)
            if let lastDemo { choices.removeAll { $0 == lastDemo } }
            let pick = choices.randomElement(using: &rng)!
            lastDemo = pick
            begin(pick)
            untilDemo = (active?.duration ?? 0) + (settings.clock == .off ? Self.demoPause : Self.demoClockTime)
        } else if active == nil, settings.clock != .off, silentFor >= Self.clockAfter {
            begin(.clock, text: settings.clock.text(for: now))
        }
    }

    /// Seconds of silence before the clock shows.
    static let clockAfter = 4.0
    /// In demo mode, the gap between effects: the clock shows this long, or with no clock the deck rests briefly.
    static let demoClockTime = 6.0, demoPause = 1.5
    private var silentFor = 0.0
    private var untilDemo = 0.0
    private var lastDemo: PlayableEffect?
    /// The clock or a demo effect is playing. Music ends it.
    private var idleShow: Bool {
        guard let active, !poweredOff else { return false }
        return active.kind == .clock || startedIdle
    }
    private var startedIdle = false
    /// A title waiting for the current effect to end.
    private var pendingTitle: String?
    private var lastTitle: String?

    /// How long a due effect waits for a beat before starting anyway.
    static let beatWait = 3.0
    /// Time since the last effect started.
    private var sinceLast = 0.0

    /// Plays an intro when the deck starts or its source changes: one of the user's picks, at random, and not
    /// the one played last time when there's a choice.
    public mutating func handle(_ event: DeckEvent) {
        switch event {
        case .launched, .sourceChanged:
            var choices = EffectKind.intros.filter(settings.intros.contains)
            if choices.count > 1, let lastIntro { choices.removeAll { $0 == lastIntro } }
            guard let pick = choices.randomElement(using: &rng) else { return }
            lastIntro = pick
            start(pick)
        case .trackChanged(let title):
            guard settings.trackTitles, title != lastTitle, !SegmentFont.columns(title).isEmpty else { return }
            lastTitle = title
            pendingTitle = title
        }
    }

    /// Plays the power-off animation, if the user wants it, and holds its dark last frame from then on.
    /// Returns how long to wait before quitting: 0 when there's no animation.
    public mutating func powerOff() -> Double {
        guard settings.powerOff else { return 0 }
        start(.powerOff)
        poweredOff = true
        return EffectKind.powerOff.duration
    }

    /// Starts an effect now, whether or not effects are enabled. Used by "Play Now".
    public mutating func start(_ kind: EffectKind) { start(.kind(kind)) }

    public mutating func start(_ effect: PlayableEffect) {
        begin(effect)
        startedIdle = false
        sinceLast = 0
        untilNext = nextGap()
    }

    private mutating func begin(_ effect: PlayableEffect) {
        switch effect {
        case .kind(let kind): begin(kind)
        case .picture(let picture): begin(.picture, picture: picture)
        }
    }

    /// Starts an effect without touching the random effects' timing. Effects started in silence are idle ones.
    private mutating func begin(_ kind: EffectKind, text: String? = nil, picture: ScenePicture? = nil) {
        guard !poweredOff else { return }
        active = ActiveEffect(kind: kind, progress: 0, reversed: Bool.random(using: &rng), seed: rng.next(), text: text,
                              picture: picture)
        // The clock arriving, after silence or after a demo effect, decodes in rather than appearing at once.
        if kind == .clock { active?.transition = 0 }
        startedIdle = silentFor > 0 && kind != .title
    }

    private mutating func nextGap() -> Double {
        settings.frequency.meanInterval * Double.random(in: 0.5...1.5, using: &rng)
    }
}

/// Which cells an effect lights, and in which color.
public enum EffectPattern {
    public static func accent(_ e: ActiveEffect, band: Int, row: Int, bands: Int, rows: Int) -> EffectInk {
        var u = (Double(band) + 0.5) / Double(bands)
        if e.reversed { u = 1 - u }
        let v = (Double(row) + 0.5) / Double(rows)
        let p = e.progress
        let rowStep = 1 / Double(rows)

        switch e.kind {
        case .wave:
            // A bundle of energy crosses the deck, strongest in its middle. Inside it, crests run
            // faster than the bundle moves, so each column bobs up and down as the wave goes through.
            let center = -0.25 + p * 1.5
            let distance = (u - center) / 0.22
            let envelope = exp(-distance * distance)
            guard envelope > 0.05 else { return .off }
            let crest = sin(2 * .pi * (u * 2.5 - p * 8))
            let height = envelope * (0.55 + 0.45 * crest)
            guard v <= height else { return .off }
            return v > height - rowStep ? .accent2 : .accent1
        case .scan:
            let head = p * 1.3
            let behind = head - u
            if behind >= 0, behind < 1.5 / Double(bands) { return .accent2 }
            if behind >= 0, behind < 0.25 {
                // The trail thins out: fewer rows light the further back a column is.
                return v < 1 - behind / 0.25 ? .accent1 : .off
            }
            return .off
        case .sparkle:
            // Each cell rerolls 10 times over the effect. Density rises then falls.
            let tick = UInt64(p * 10)
            let density = sin(.pi * p) * 0.18
            var h = SplitMix64(seed: e.seed ^ UInt64(band) &* 0x9E37_79B1 ^ UInt64(row) &* 0x85EB_CA6B ^ tick &* 0xC2B2_AE35)
            let roll = Double(h.next() % 10_000) / 10_000
            guard roll < density else { return .off }
            return roll < density / 2 ? .accent1 : .accent2
        case .ripple:
            let dx = (u - 0.5) * 2, dy = v * 1.2
            let d = (dx * dx + dy * dy).squareRoot()
            let ring = p * 2.2
            let width = rowStep * 1.4
            if abs(d - ring) < width { return .accent1 }
            if abs(d - (ring - 0.45)) < width { return .accent2 }
            return .off
        case .powerOn:
            return powerOn(p, band: band, row: row, bands: bands, rows: rows)
        case .spiral:
            return spiral(p, u: u, v: v)
        case .powerOff:
            return powerOff(p, u: u, v: v, bands: bands, rows: rows)
        case .logo:
            return SegmentText.ink(SegmentText.logo, progress: p, scroll: true, band: band, row: row, bands: bands, rows: rows)
        case .title:
            return SegmentText.ink(e.columns, progress: p, scroll: true, band: band, row: row, bands: bands, rows: rows)
        case .clock:
            return ClockTransition.ink(e, band: band, row: row, bands: bands, rows: rows)
        case .skyline, .mountains, .sunset:
            return ScenePicture.of(e.kind)!.ink(progress: p, u: u, row: row, rows: rows)
        case .picture:
            return e.picture?.ink(progress: p, u: u, row: row, rows: rows) ?? .off
        }
    }

    /// The floor is about three times as wide as it is deep, so distances across count for more.
    private static func spiral(_ p: Double, u: Double, v: Double) -> EffectInk {
        let dx = (u - 0.5) * 2.6, dy = (v - 0.5) * 1.2
        let r = (dx * dx + dy * dy).squareRoot()
        let farthest = (1.3 * 1.3 + 0.6 * 0.6).squareRoot()
        // The arms reach out over the first 45%, and the middle clears from 60% on.
        let reach = min(1, p / 0.45) * farthest * 1.05
        let cleared = max(0, (p - 0.6) / 0.4) * farthest * 1.05
        guard r <= reach, r >= cleared else { return .off }
        // Turns of the arm: around the middle, less a twist that grows outward, plus a steady spin.
        let turn = atan2(dy, dx) / (2 * .pi) - r * 0.9 + p * 1.8
        let twice = turn * 2
        guard twice - twice.rounded(.down) < 0.4 else { return .off }
        // Near the growing edge the arms burn white.
        if reach < farthest, reach - r < 0.08 { return .peak }
        return Int(twice.rounded(.down)) & 1 == 0 ? .accent1 : .accent2
    }

    /// Like an old tube set switching off: a flash, a fold to one line, and a shrink to a point.
    private static func powerOff(_ p: Double, u: Double, v: Double, bands: Int, rows: Int) -> EffectInk {
        let halfRow = 0.5 / Double(rows), halfBand = 0.5 / Double(bands)
        switch p {
        case ..<0.12:
            return .lit
        case ..<0.55:
            // Top and bottom close in on the middle row.
            let q = (p - 0.12) / 0.43
            return abs(v - 0.5) <= (1 - q) * 0.5 + halfRow ? (abs(v - 0.5) <= halfRow * 2 ? .peak : .lit) : .off
        case ..<0.9:
            // The line shrinks from both ends.
            let q = (p - 0.55) / 0.35
            return abs(v - 0.5) <= halfRow * 2 && abs(u - 0.5) <= (1 - q) * 0.5 + halfBand ? .peak : .off
        default:
            return .off
        }
    }

    /// Four steps, after the head unit's loading show.
    private static func powerOn(_ p: Double, band: Int, row: Int, bands: Int, rows: Int) -> EffectInk {
        let v = (Double(row) + 0.5) / Double(rows)
        switch p {
        case ..<0.3:
            // Every third group of columns pulses, and the lit groups step along about ten times a second.
            let tick = Int(p * 40), group = band * 8 / max(1, bands)
            guard (group + tick) % 3 == 0 else { return .off }
            let height = 0.35 + 0.65 * abs(sin(Double(tick) * 1.7 + Double(group)))
            return v < height ? .trail : .off
        case ..<0.5:
            // The floor fills front to back in the bar color...
            return v < (p - 0.3) / 0.2 ? .lit : .off
        case ..<0.68:
            // ...then in the trail color over it.
            return v < (p - 0.5) / 0.18 ? .trail : .lit
        case ..<0.9:
            // Colored stripes scroll back while the floor clears from the front.
            let q = (p - 0.68) / 0.22
            guard v >= q else { return .off }
            let inks: [EffectInk] = [.accent1, .lit, .trail]
            return inks[(row / 2 + Int(q * Double(rows))) % inks.count]
        default:
            return .off
        }
    }
}

/// A picture drawn in segments across the back of the floor. Each is a small bitmap, so new ones are data,
/// and people can import their own (`FaceplateFile`).
public struct ScenePicture: Hashable, Codable, Sendable {
    public var name: String
    /// Top row first. `#` lights a segment.
    public var rows: [String]

    public init(name: String, rows: [String]) { (self.name, self.rows) = (name, rows) }

    private enum CodingKeys: String, CodingKey { case name, rows }

    /// A shared picture may leave out its name.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        rows = try c.decode([String].self, forKey: .rows)
    }

    /// The built-in pictures' names. An import with one of these names is renamed.
    public static let builtInNames: [String] = EffectKind.scenes.map(\.displayName)

    /// The picture fills the floor from this share of its depth to the far edge.
    static let start = 0.3

    public static func of(_ kind: EffectKind) -> ScenePicture? {
        switch kind {
        case .skyline: skyline
        case .mountains: mountains
        case .sunset: sunset
        default: nil
        }
    }

    /// The picture rises in from the front of its area, holds, then sinks away.
    func ink(progress p: Double, u: Double, row: Int, rows deckRows: Int) -> EffectInk {
        let first = Int((Double(deckRows) * Self.start).rounded())
        guard row >= first, !rows.isEmpty else { return .off }
        let depth = (Double(row - first) + 0.5) / Double(deckRows - first)
        guard depth < min(1, p / 0.15, (1 - p) / 0.15) else { return .off }
        let y = min(rows.count - 1, Int((1 - depth) * Double(rows.count)))
        let line = Array(rows[y])
        let x = min(line.count - 1, max(0, Int(u * Double(line.count))))
        return line[x] == "#" ? .trail : .off
    }

    static let skyline = ScenePicture(name: "Skyline", rows: [
        "..........#.............",
        "..........#.......#.....",
        "...##....###......#.....",
        "...##....###.....###..#.",
        "#..##.##.###.##..###.##.",
        "#.###.##.###.##.####.###",
        "######.#######.#####.###",
        "########################",
    ])

    static let mountains = ScenePicture(name: "Mountains", rows: [
        "......#.................",
        ".....###..........#.....",
        "....#####........###....",
        "...#######..#...#####...",
        "..############.#######..",
        ".######################.",
        "########################",
        "########################",
    ])

    static let sunset = ScenePicture(name: "Sunset", rows: [
        ".........######.........",
        ".......##########.......",
        "......############......",
        ".....##############.....",
        "........................",
        "....################....",
        "........................",
        "..####################..",
    ])
}
