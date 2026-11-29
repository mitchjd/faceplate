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

    public var displayName: String {
        switch self {
        case .wave: "Wave"
        case .scan: "Scanner"
        case .sparkle: "Sparkle"
        case .ripple: "Ripple"
        }
    }

    /// Seconds from start to finish.
    public var duration: Double {
        switch self {
        case .wave: 3.0
        case .scan: 1.6
        case .sparkle: 2.5
        case .ripple: 2.2
        }
    }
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
    /// Which kinds may play. An empty set plays nothing.
    public var kinds: Set<EffectKind>

    public init(enabled: Bool, frequency: EffectFrequency, kinds: Set<EffectKind>) {
        (self.enabled, self.frequency, self.kinds) = (enabled, frequency, kinds)
    }

    public static let `default` = EffectSettings(enabled: true, frequency: .occasional, kinds: Set(EffectKind.allCases))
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

    /// Starts an effect now, whether or not effects are enabled. Used by "Play Effect Now".
    public mutating func start(_ kind: EffectKind) {
        active = ActiveEffect(kind: kind, progress: 0, reversed: Bool.random(using: &rng), seed: rng.next())
        untilNext = nextGap()
    }

    private mutating func nextGap() -> Double {
        settings.frequency.meanInterval * Double.random(in: 0.5...1.5, using: &rng)
    }
}

/// Which cells an effect lights. Returns 0 for none, 1 for the first accent, 2 for the second.
public enum EffectPattern {
    public static func accent(_ e: ActiveEffect, band: Int, row: Int, bands: Int, rows: Int) -> Int {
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
            guard envelope > 0.05 else { return 0 }
            let crest = sin(2 * .pi * (u * 2.5 - p * 8))
            let height = envelope * (0.55 + 0.45 * crest)
            guard v <= height else { return 0 }
            return v > height - rowStep ? 2 : 1
        case .scan:
            let head = p * 1.3
            let behind = head - u
            if behind >= 0, behind < 1.5 / Double(bands) { return 2 }
            if behind >= 0, behind < 0.25 {
                // The trail thins out: fewer rows light the further back a column is.
                return v < 1 - behind / 0.25 ? 1 : 0
            }
            return 0
        case .sparkle:
            // Each cell rerolls 10 times over the effect. Density rises then falls.
            let tick = UInt64(p * 10)
            let density = sin(.pi * p) * 0.18
            var h = SplitMix64(seed: e.seed ^ UInt64(band) &* 0x9E37_79B1 ^ UInt64(row) &* 0x85EB_CA6B ^ tick &* 0xC2B2_AE35)
            let roll = Double(h.next() % 10_000) / 10_000
            guard roll < density else { return 0 }
            return roll < density / 2 ? 1 : 2
        case .ripple:
            let dx = (u - 0.5) * 2, dy = v * 1.2
            let d = (dx * dx + dy * dy).squareRoot()
            let ring = p * 2.2
            let width = rowStep * 1.4
            if abs(d - ring) < width { return 1 }
            if abs(d - (ring - 0.45)) < width { return 2 }
            return 0
        }
    }
}
