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
    /// Scene pictures: a picture in the trail color fills the back of the floor while the bars play in front.
    case skyline, mountains, sunset

    public var displayName: String {
        switch self {
        case .wave: "Wave"
        case .scan: "Scanner"
        case .sparkle: "Sparkle"
        case .ripple: "Ripple"
        case .powerOn: "Power On"
        case .skyline: "Skyline"
        case .mountains: "Mountains"
        case .sunset: "Sunset"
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
        case .skyline, .mountains, .sunset: 7.0
        }
    }

    /// The bars stay in front of a scene picture. Every other effect draws over the bars.
    public var drawsBehindAudio: Bool { ScenePicture.of(self) != nil }

    public static let sweeps: [EffectKind] = [.wave, .scan, .sparkle, .ripple]
    public static let scenes: [EffectKind] = [.skyline, .mountains, .sunset]
}

/// The colors an effect can light a segment in.
public enum EffectInk: Hashable, Sendable {
    case off, accent1, accent2
    /// The theme's bar color.
    case lit
    /// The theme's trail color.
    case trail
}

/// Things that happen to a deck, which can start an effect.
public enum DeckEvent: Sendable {
    case launched
    case sourceChanged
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
    /// Plays the power-on animation when the deck starts and when the audio source changes.
    public var powerOn: Bool

    public init(enabled: Bool, frequency: EffectFrequency, kinds: Set<EffectKind>, powerOn: Bool = true) {
        (self.enabled, self.frequency, self.kinds, self.powerOn) = (enabled, frequency, kinds, powerOn)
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
        powerOn = try c.decodeIfPresent(Bool.self, forKey: .powerOn) ?? d.powerOn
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

    public init(settings: EffectSettings, seed: UInt64) {
        self.settings = settings
        rng = SplitMix64(seed: seed)
        untilNext = nextGap()
    }

    /// Advances time and returns the effect to draw this frame, if any.
    public mutating func step(dt: Double) -> ActiveEffect? {
        if var effect = active {
            effect.progress += dt / effect.kind.duration
            active = effect.progress < 1 ? effect : nil
            return active
        }
        guard settings.enabled, !settings.kinds.isEmpty else { return nil }
        untilNext -= dt
        if untilNext <= 0 {
            start(settings.kinds.randomElement(using: &rng)!)
        }
        return active
    }

    /// Plays the power-on animation when the deck starts or its source changes, if the user wants it.
    public mutating func handle(_ event: DeckEvent) {
        switch event {
        case .launched, .sourceChanged:
            if settings.powerOn { start(.powerOn) }
        }
    }

    /// Starts an effect now, whether or not effects are enabled. Used by "Play Effect Now".
    public mutating func start(_ kind: EffectKind) {
        active = ActiveEffect(kind: kind, progress: 0, reversed: Bool.random(using: &rng), seed: rng.next())
        untilNext = nextGap()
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
        case .skyline, .mountains, .sunset:
            return ScenePicture.of(e.kind)!.ink(progress: p, u: u, row: row, rows: rows)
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

/// A picture drawn in segments across the back of the floor. Each is a small bitmap, so new ones are data.
public struct ScenePicture: Sendable {
    /// Top row first. `#` lights a segment.
    public let rows: [String]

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

    static let skyline = ScenePicture(rows: [
        "..........#.............",
        "..........#.......#.....",
        "...##....###......#.....",
        "...##....###.....###..#.",
        "#..##.##.###.##..###.##.",
        "#.###.##.###.##.####.###",
        "######.#######.#####.###",
        "########################",
    ])

    static let mountains = ScenePicture(rows: [
        "......#.................",
        ".....###..........#.....",
        "....#####........###....",
        "...#######..#...#####...",
        "..############.#######..",
        ".######################.",
        "########################",
        "########################",
    ])

    static let sunset = ScenePicture(rows: [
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
