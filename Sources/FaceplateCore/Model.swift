import Foundation

public struct BundleID: Hashable, Codable, Sendable {
    public let raw: String
    public init(_ raw: String) { self.raw = raw }
}

public enum AudioSource: Hashable, Codable, Sendable {
    case system
    case app(BundleID)
}

public struct RGBA: Hashable, Codable, Sendable {
    public var r, g, b, a: Float
    public init(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }
}

/// How the spectrum is measured and drawn. Presets are values, so user-made styles need no code.
public struct SpectrumStyle: Hashable, Codable, Sendable {
    public var bands: Int
    public var rows: Int
    /// 0 draws a flat grid, higher values narrow the far edge of the floor.
    public var tilt: Double
    public var minHz: Double
    public var maxHz: Double
    /// The level shown as an empty bar. 0 dBFS is a full bar.
    public var floorDB: Double
    /// Time constant for rising bars, in seconds.
    public var attackTime: Double
    /// How fast bars fall, in full bars per second.
    public var decayPerSecond: Double
    public var peakHold: TimeInterval
    public var peakFallPerSecond: Double
    /// The dark gap between neighbouring segments, as a fraction of a column's width and a row's height.
    public var gapX: Double
    public var gapY: Double
    /// When the music cuts out, peak caps stay where they are for up to this long, then blink out one by one
    /// instead of falling. 0 lets them fall as usual.
    public var cutPeakHold: Double
    /// How fast bars fall right after the music cuts out, in full bars per second.
    public var cutDecayPerSecond: Double
    /// Seconds between bass trail steps. Each step the trail moves one band to the right and a new mark,
    /// at the current bass level, enters at the left. 0 stops the trail.
    public var trailStep: Double
    /// Decibels per octave added above 1 kHz and taken off below it. Music has less energy up high, so without
    /// it the treble bars sit low.
    public var slopeDB: Double
    /// The most the analyzer turns audio up or down, in decibels, so the bars fill the same share of the display
    /// whatever the volume. 0 shows levels as they are.
    public var autoGainDB: Double
    /// Seconds between display updates. The bars hold still between them and move a whole segment at a time,
    /// like a head unit's display. 0 updates every frame.
    public var tick: Double
    /// The fastest a bar climbs, in full bars per second, so a hit climbs segment by segment. 0 leaves rising to
    /// `attackTime` alone.
    public var riseRate: Double

    public init(bands: Int, rows: Int, tilt: Double, minHz: Double, maxHz: Double, floorDB: Double,
                attackTime: Double, decayPerSecond: Double, peakHold: TimeInterval, peakFallPerSecond: Double,
                gapX: Double, gapY: Double, cutPeakHold: Double, cutDecayPerSecond: Double, trailStep: Double,
                slopeDB: Double = 0, autoGainDB: Double = 0, tick: Double = 0, riseRate: Double = 0) {
        (self.bands, self.rows, self.tilt, self.minHz, self.maxHz) = (bands, rows, tilt, minHz, maxHz)
        (self.floorDB, self.attackTime, self.decayPerSecond) = (floorDB, attackTime, decayPerSecond)
        (self.peakHold, self.peakFallPerSecond, self.gapX, self.gapY) = (peakHold, peakFallPerSecond, gapX, gapY)
        (self.cutPeakHold, self.cutDecayPerSecond, self.trailStep) = (cutPeakHold, cutDecayPerSecond, trailStep)
        (self.slopeDB, self.autoGainDB, self.tick, self.riseRate) = (slopeDB, autoGainDB, tick, riseRate)
    }

    public static let headUnit = SpectrumStyle(
        bands: 24, rows: 16, tilt: 0.45, minHz: 40, maxHz: 16_000, floorDB: -36,
        attackTime: 0.02, decayPerSecond: 1.6, peakHold: 0.6, peakFallPerSecond: 0.8, gapX: 0.22, gapY: 0.42,
        cutPeakHold: 1.4, cutDecayPerSecond: 4, trailStep: 0.073,
        slopeDB: 3, autoGainDB: 30, tick: 1.0 / 30, riseRate: 4)
}

extension SpectrumStyle {
    /// Fields added after a style was saved take the head unit's value.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SpectrumStyle.headUnit
        bands = try c.decodeIfPresent(Int.self, forKey: .bands) ?? d.bands
        rows = try c.decodeIfPresent(Int.self, forKey: .rows) ?? d.rows
        tilt = try c.decodeIfPresent(Double.self, forKey: .tilt) ?? d.tilt
        minHz = try c.decodeIfPresent(Double.self, forKey: .minHz) ?? d.minHz
        maxHz = try c.decodeIfPresent(Double.self, forKey: .maxHz) ?? d.maxHz
        floorDB = try c.decodeIfPresent(Double.self, forKey: .floorDB) ?? d.floorDB
        attackTime = try c.decodeIfPresent(Double.self, forKey: .attackTime) ?? d.attackTime
        decayPerSecond = try c.decodeIfPresent(Double.self, forKey: .decayPerSecond) ?? d.decayPerSecond
        peakHold = try c.decodeIfPresent(TimeInterval.self, forKey: .peakHold) ?? d.peakHold
        peakFallPerSecond = try c.decodeIfPresent(Double.self, forKey: .peakFallPerSecond) ?? d.peakFallPerSecond
        gapX = try c.decodeIfPresent(Double.self, forKey: .gapX) ?? d.gapX
        gapY = try c.decodeIfPresent(Double.self, forKey: .gapY) ?? d.gapY
        cutPeakHold = try c.decodeIfPresent(Double.self, forKey: .cutPeakHold) ?? d.cutPeakHold
        cutDecayPerSecond = try c.decodeIfPresent(Double.self, forKey: .cutDecayPerSecond) ?? d.cutDecayPerSecond
        trailStep = try c.decodeIfPresent(Double.self, forKey: .trailStep) ?? d.trailStep
        slopeDB = try c.decodeIfPresent(Double.self, forKey: .slopeDB) ?? d.slopeDB
        autoGainDB = try c.decodeIfPresent(Double.self, forKey: .autoGainDB) ?? d.autoGainDB
        tick = try c.decodeIfPresent(Double.self, forKey: .tick) ?? d.tick
        riseRate = try c.decodeIfPresent(Double.self, forKey: .riseRate) ?? d.riseRate
    }
}

/// A display style with a name, so it can be picked, shared and imported. Encoded flat: the name beside the
/// style's own fields.
public struct NamedStyle: Hashable, Codable, Sendable {
    public var name: String
    public var style: SpectrumStyle

    public init(name: String, style: SpectrumStyle) { (self.name, self.style) = (name, style) }

    private enum CodingKeys: String, CodingKey { case name }

    public init(from decoder: Decoder) throws {
        name = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .name) ?? ""
        style = try SpectrumStyle(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try style.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
    }
}

extension SpectrumStyle {
    /// The built-in styles.
    public static let presets = [NamedStyle(name: "Head Unit", style: .headUnit)]
}

/// How lit segments render: the neon finish. Part of a theme, so imported themes can restyle it.
/// The drawing passes (cells, then bloom, then glass) are fixed. These values tune each pass.
public struct Look: Hashable, Codable, Sendable {
    /// Strength of the wide halo that bleeds across neighbouring segments. 0 turns it off.
    public var bloom: Float
    /// Width of that halo, in points.
    public var bloomRadius: Float
    /// 0 gives square segments, 1 fully rounded ends.
    public var cornerRadius: Float
    /// Lit segments whiten toward their centre, like an overdriven backlight.
    public var hotCore: Float
    /// Seconds a segment takes to fade after it switches off. 0 switches it off instantly.
    public var afterglow: Double
    /// Strength of the faint horizontal lines across the display.
    public var scanlines: Float
    /// Strength of the reflection sheen and edge shading on the panel. Only drawn with Background set to Panel.
    public var glass: Float

    public init(bloom: Float, bloomRadius: Float, cornerRadius: Float, hotCore: Float,
                afterglow: Double, scanlines: Float, glass: Float) {
        (self.bloom, self.bloomRadius, self.cornerRadius) = (bloom, bloomRadius, cornerRadius)
        (self.hotCore, self.afterglow, self.scanlines, self.glass) = (hotCore, afterglow, scanlines, glass)
    }

    /// The backlit LCD look, and the fallback for imported themes that don't set one.
    public static let headUnit = Look(bloom: 0.75, bloomRadius: 12, cornerRadius: 0.25, hotCore: 0.18,
                                      afterglow: 0.06, scanlines: 0.08, glass: 0.6)
}

public struct Theme: Hashable, Codable, Sendable {
    public var name: String
    /// The bars' base color. With the gradient on it is the front row's, and the rows fade up to `litTop`.
    public var lit: RGBA
    /// The top row's color with the gradient on. Nil fades `lit` toward white.
    public var litTop: RGBA?
    public var peak: RGBA
    /// Unlit cells, kept faintly visible like a real display. Drawn with either background. Its alpha must stay
    /// below 0.3, the point where renderers treat a segment as lit.
    public var ghost: RGBA
    /// The panel behind the floor, with Background set to Panel. It follows the floor's shape and fades out past it.
    public var background: RGBA
    /// Each lit segment's own tight halo. `look.bloom` adds the wide one.
    public var glow: Float
    /// Two colors for effects, picked to stand apart from the audio bars.
    public var accents: [RGBA]
    /// The bass trail's color. Scene pictures and the power-on animation use it too.
    public var trail: RGBA
    /// Side meter colors from the bottom up: normal, loud, and near the top.
    public var meter: [RGBA]
    public var look: Look

    public init(name: String, lit: RGBA, peak: RGBA, ghost: RGBA, background: RGBA, glow: Float, accents: [RGBA],
                trail: RGBA, meter: [RGBA] = Theme.defaultMeter, litTop: RGBA? = nil, look: Look) {
        (self.name, self.lit, self.peak, self.ghost, self.background) = (name, lit, peak, ghost, background)
        (self.glow, self.accents, self.trail, self.meter, self.look) = (glow, accents, trail, meter, look)
        self.litTop = litTop
    }

    /// How far toward white a color fades by the top row, for colors with no top color of their own.
    static let topLift: Float = 0.45

    /// `color` as the gradient shows it at `row` of `rows`, counting from the front: the color itself at the
    /// front row, fading up to `litTop` for `lit` and toward white for every other color. Each segment gets one
    /// flat color, so the gradient steps from row to row.
    public func shaded(_ color: RGBA, row: Int, rows: Int) -> RGBA {
        let t = Float(row) / Float(max(1, rows - 1))
        if color == lit, let litTop { return lit.mixed(with: litTop, t) }
        var top = color.mixed(with: RGBA(1, 1, 1, color.a), Self.topLift)
        top.a = color.a
        return color.mixed(with: top, t)
    }

    /// `lit` as it looks high up a bar. Frequency labels and the menu bar meter use it.
    public var brightLit: RGBA { shaded(lit, row: 7, rows: 10) }

    /// Green, amber, red, like a car stereo's level ladder.
    public static let defaultMeter = [RGBA(0.15, 0.95, 0.45), RGBA(1, 0.6, 0.1), RGBA(1, 0.15, 0.1)]

    /// Each preset has its own look, tuned to its colors. A bright color such as green needs less bloom
    /// than cyan, or the glow swallows the gaps between segments.
    public static let presets: [Theme] = [
        // After 90s JDM head units: cyan bars, white peak caps, a red bass trail, and a purple unlit grid.
        // The bars fade from royal blue at the front to pale cyan at the top.
        Theme(name: "Head Unit", lit: RGBA(0.08, 0.36, 1), peak: RGBA(0.92, 0.96, 1), ghost: RGBA(0.62, 0.22, 1, 0.11),
              background: RGBA(0.035, 0.012, 0.05), glow: 0.45, accents: [RGBA(1, 0.55, 0.1), RGBA(1, 0.2, 0.6)],
              trail: RGBA(1, 0.18, 0.12), litTop: RGBA(0.45, 0.94, 1), look: .headUnit),
        // Vacuum fluorescent displays glow softer and fade slower than an LCD.
        Theme(name: "Amber VFD", lit: RGBA(1, 0.62, 0.1), peak: RGBA(1, 0.9, 0.6), ghost: RGBA(1, 0.62, 0.1, 0.1),
              background: RGBA(0.03, 0.02, 0.01), glow: 0.45, accents: [RGBA(0.3, 0.85, 1), RGBA(1, 1, 0.92)],
              trail: RGBA(1, 0.3, 0.08), litTop: RGBA(1, 0.88, 0.5), look: Look(bloom: 0.85, bloomRadius: 13, cornerRadius: 0.4, hotCore: 0.22,
                         afterglow: 0.2, scanlines: 0.06, glass: 0.45)),
        Theme(name: "Green VFD", lit: RGBA(0.2, 0.95, 0.6), peak: RGBA(0.85, 1, 0.9), ghost: RGBA(0.2, 0.95, 0.6, 0.09),
              background: RGBA(0.01, 0.03, 0.02), glow: 0.3, accents: [RGBA(1, 0.65, 0.15), RGBA(1, 1, 0.92)],
              trail: RGBA(1, 0.65, 0.15), litTop: RGBA(0.7, 1, 0.85), look: Look(bloom: 0.45, bloomRadius: 9, cornerRadius: 0.35, hotCore: 0.08,
                         afterglow: 0.16, scanlines: 0.04, glass: 0.45)),
        Theme(name: "Magenta", lit: RGBA(1, 0.25, 0.85), peak: RGBA(0.35, 0.9, 1), ghost: RGBA(0.55, 0.2, 1, 0.12),
              background: RGBA(0.03, 0.01, 0.04), glow: 0.45, accents: [RGBA(0.3, 0.9, 1), RGBA(1, 0.9, 0.2)],
              trail: RGBA(1, 0.9, 0.2), litTop: RGBA(1, 0.68, 0.95), look: Look(bloom: 0.7, bloomRadius: 12, cornerRadius: 0.25, hotCore: 0.15,
                         afterglow: 0.12, scanlines: 0.08, glass: 0.6)),
    ]
}

extension Theme {
    /// A built-in theme always loads as this version defines it, so retuning a preset reaches decks saved
    /// before. The user's own tweaks are kept apart, in `DeckConfig.lookAdjustments`.
    /// Other themes fill missing fields with fallbacks.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decode(String.self, forKey: .name)
        if let preset = Theme.presets.first(where: { $0.name == name }) {
            self = preset
            return
        }
        let peak = try c.decode(RGBA.self, forKey: .peak)
        self.name = name
        self.peak = peak
        lit = try c.decode(RGBA.self, forKey: .lit)
        litTop = try c.decodeIfPresent(RGBA.self, forKey: .litTop)
        ghost = try c.decode(RGBA.self, forKey: .ghost)
        background = try c.decode(RGBA.self, forKey: .background)
        glow = try c.decode(Float.self, forKey: .glow)
        accents = try c.decodeIfPresent([RGBA].self, forKey: .accents) ?? [peak, peak]
        trail = try c.decodeIfPresent(RGBA.self, forKey: .trail) ?? peak
        meter = try c.decodeIfPresent([RGBA].self, forKey: .meter) ?? Theme.defaultMeter
        look = try c.decodeIfPresent(Look.self, forKey: .look) ?? .headUnit
    }
}

/// One analysis result. Every array has one value per band, in 0...1.
public struct SpectrumFrame: Sendable, Equatable {
    public var levels: [Float]
    public var peaks: [Float]
    /// The bass trail: where the bass sat within its recent range a few moments ago, one mark per band. Index 0,
    /// at the left, is the newest. Marks move one band right per `SpectrumStyle.trailStep` and keep their height.
    public var trail: [Float]
    /// A kick or other sharp bass hit starts this frame.
    public var beat: Bool
    /// The music jumps up from a quieter stretch on this beat, like the drop after a breakdown.
    public var drop: Bool

    public init(levels: [Float], peaks: [Float], trail: [Float]? = nil, beat: Bool = false, drop: Bool = false) {
        (self.levels, self.peaks, self.beat, self.drop) = (levels, peaks, beat, drop)
        self.trail = trail ?? Array(repeating: 0, count: levels.count)
    }

    /// Nothing worth showing is playing.
    public var isSilent: Bool { (levels.max() ?? 0) < 0.08 }

    public static func silent(bands: Int) -> SpectrumFrame {
        let zero = [Float](repeating: 0, count: bands)
        return SpectrumFrame(levels: zero, peaks: zero, trail: zero)
    }
}

/// A rectangle in the deck's own space, with 0...1 on both axes and the origin at the bottom left.
public struct UnitRect: Hashable, Codable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
    public static let full = UnitRect(x: 0, y: 0, width: 1, height: 1)
}

/// Everything a deck can show. A new readout, such as a clock or track title, is a new case.
public enum DisplayElement: Hashable, Codable, Sendable {
    case spectrum(SpectrumStyle)
    /// Frequency markings under the bars, such as 60, 1K and 16K, lined up with the spectrum's bands.
    case frequencyLabels
}

public struct PlacedElement: Hashable, Codable, Sendable {
    public var element: DisplayElement
    public var rect: UnitRect
    public init(element: DisplayElement, rect: UnitRect) { (self.element, self.rect) = (element, rect) }
}

public struct WindowFrame: Hashable, Codable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
}

/// Which way the bars grow. Rotating the deck rotates its whole layout, so future readouts turn with it.
public enum Orientation: String, Hashable, Codable, Sendable, CaseIterable {
    case up, right, down, left

    public var isVertical: Bool { self == .right || self == .left }

    /// Where a rect in the deck's own space lands on screen. Both use 0...1 with the origin at the bottom left.
    public func apply(to r: UnitRect) -> UnitRect {
        switch self {
        case .up: r
        case .right: UnitRect(x: r.y, y: 1 - r.x - r.width, width: r.height, height: r.width)
        case .down: UnitRect(x: 1 - r.x - r.width, y: 1 - r.y - r.height, width: r.width, height: r.height)
        case .left: UnitRect(x: 1 - r.y - r.height, y: r.x, width: r.height, height: r.width)
        }
    }
}

/// Preset window sizes. Medium is the default. Vertical orientations swap width and height.
/// Large and Extra Large also show a finer grid (`GridDensity`), so they stay as crisp as Medium.
public enum DeckSize: String, CaseIterable, Sendable {
    case small, medium, large, extraLarge

    public var displayName: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }

    public func dimensions(for orientation: Orientation) -> (width: Double, height: Double) {
        let (w, h): (Double, Double) = switch self {
        case .small: (400, 135)
        case .medium: (600, 200)
        case .large: (1020, 340)
        case .extraLarge: (1440, 480)
        }
        return orientation.isVertical ? (h, w) : (w, h)
    }
}

/// A bigger deck shows more segments as well as bigger ones. Scaling only the segments would also scale their
/// rounded corners and halos, which then read as blur. Each axis steps on its own: the deck's length across the
/// bands sets how many bands there are, and its length up the bars sets the rows. Medium and smaller show the
/// style as designed.
public enum GridDensity {
    /// The size against Medium at which an axis steps up, and what its count is multiplied by from there.
    /// Between steps the segments grow, so a deck just below a step has slightly larger segments than Medium.
    static let steps: [(from: Double, scale: Double)] = [(1.25, 1.25), (1.5, 1.5), (2, 2)]

    public static func scale(forSize ratio: Double) -> Double {
        steps.last { ratio >= $0.from }?.scale ?? 1
    }
}

extension SpectrumStyle {
    /// This style on a deck `across` times Medium's length across the bands and `up` times its height.
    public func fitted(across: Double, up: Double) -> SpectrumStyle {
        var s = self
        s.bands = Int((Double(bands) * GridDensity.scale(forSize: across)).rounded())
        s.rows = Int((Double(rows) * GridDensity.scale(forSize: up)).rounded())
        // The trail steps one band at a time, so with more bands it steps faster to cross in the same time.
        s.trailStep = trailStep * Double(bands) / Double(s.bands)
        return s
    }
}

public enum FrameRate: Int, Hashable, Codable, Sendable, CaseIterable {
    case smooth = 60
    case batterySaver = 30
}

/// The user's tweaks on top of a theme's look. Each value multiplies the theme's own, so 1 changes nothing.
public struct LookAdjustment: Hashable, Codable, Sendable {
    /// Scales both the wide bloom and each segment's own halo.
    public var glow: Double
    public var afterglow: Double
    public var scanlines: Double
    /// Scales how far every theme color sits from grey: 0 is greyscale, above 1 is more vivid.
    public var saturation: Double

    public init(glow: Double, afterglow: Double, scanlines: Double, saturation: Double = 1) {
        (self.glow, self.afterglow, self.scanlines, self.saturation) = (glow, afterglow, scanlines, saturation)
    }

    /// Adjustments saved before a field existed leave it at 1.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        glow = try c.decodeIfPresent(Double.self, forKey: .glow) ?? 1
        afterglow = try c.decodeIfPresent(Double.self, forKey: .afterglow) ?? 1
        scanlines = try c.decodeIfPresent(Double.self, forKey: .scanlines) ?? 1
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
    }

    public static let none = LookAdjustment(glow: 1, afterglow: 1, scanlines: 1)

    /// Where a theme's sliders start, and what Reset to Theme Default returns to. Most themes start at 100%.
    /// Head Unit's glow starts lower: at 100% its bloom softens the gaps between segments.
    public static func themeDefault(for theme: Theme) -> LookAdjustment {
        theme.name == "Head Unit" ? LookAdjustment(glow: 0.7, afterglow: 1, scanlines: 1) : .none
    }
}

extension Theme {
    public func adjusted(_ a: LookAdjustment) -> Theme {
        var t = self
        t.glow *= Float(a.glow)
        t.look.bloom *= Float(a.glow)
        t.look.afterglow *= a.afterglow
        t.look.scanlines *= Float(a.scanlines)
        if a.saturation != 1 {
            let s = Float(a.saturation)
            for path in [\Theme.lit, \.peak, \.ghost, \.background, \.trail] { t[keyPath: path] = t[keyPath: path].saturated(s) }
            t.litTop = t.litTop?.saturated(s)
            t.accents = t.accents.map { $0.saturated(s) }
            t.meter = t.meter.map { $0.saturated(s) }
        }
        return t
    }
}

extension RGBA {
    /// Partway from this color to `other`: 0 is this color, 1 is `other`.
    public func mixed(with other: RGBA, _ t: Float) -> RGBA {
        let t = min(max(t, 0), 1)
        return RGBA(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t, a + (other.a - a) * t)
    }

    /// Moves the color away from (above 1) or toward (below 1) the grey of the same luminance, keeping alpha.
    public func saturated(_ s: Float) -> RGBA {
        let grey = 0.2126 * r + 0.7152 * g + 0.0722 * b
        func f(_ c: Float) -> Float { min(max(grey + (c - grey) * s, 0), 1) }
        return RGBA(f(r), f(g), f(b), a)
    }
}

public struct FrequencyLabel: Hashable, Sendable {
    public var text: String
    /// Position across the floor: 0 at the first band, 1 at the last.
    public var u: Double
}

/// Where frequency labels sit along the front edge of the spectrum floor.
public enum FrequencyLabels {
    public static let candidates: [Double] = [60, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// Each label's text and position, with u from 0 at the first band to 1 at the last. Labels sit at the
    /// centre of the band that holds their frequency. One closer than `minSpacing` to the previous label is dropped.
    public static func labels(for style: SpectrumStyle, minSpacing: Double = 0.08) -> [FrequencyLabel] {
        let span = log(style.maxHz / style.minHz)
        var out: [FrequencyLabel] = []
        for f in candidates where f >= style.minHz && f <= style.maxHz {
            let band = min(style.bands - 1, Int(Double(style.bands) * log(f / style.minHz) / span))
            let u = (Double(band) + 0.5) / Double(style.bands)
            if let last = out.last, u - last.u < minSpacing { continue }
            out.append(FrequencyLabel(text: f >= 1000 ? "\(Int(f / 1000))K" : "\(Int(f))", u: u))
        }
        return out
    }
}

public struct DeckConfig: Hashable, Codable, Sendable {
    public var source: AudioSource
    public var theme: Theme
    public var layout: [PlacedElement]
    /// nil until the user first moves the window.
    public var frame: WindowFrame?
    public var opacity: Double
    public var alwaysOnTop: Bool
    /// Mouse clicks pass through to the windows underneath. The menu bar item turns it back off.
    public var clickThrough: Bool
    /// Off by default: only the lit bars and peak caps float over the desktop.
    public var background: DeckBackground
    public var orientation: Orientation
    public var frameRate: FrameRate
    public var effects: EffectSettings
    /// The user's look tweaks, by theme name. A theme with no entry draws as designed.
    public var lookAdjustments: [String: LookAdjustment]
    /// The deck window is put away. The menu bar item stays, and can show the bars instead.
    public var deckHidden: Bool
    public var menuBarDisplay: MenuBarDisplay
    public var menuBarWidth: MenuBarWidth
    /// Red marks that carry the bass level across the floor from left to right, like 90s JDM head units.
    public var showTrail: Bool
    /// Every lit segment fades from its color at the front row toward a lighter one at the top.
    public var gradient: Bool = true
    /// Level ladders up both sides of the floor. The left follows the low half of the spectrum, the right the high half.
    public var showSideMeters: Bool
    /// Themes the user imported, offered after the presets. Imported scene pictures live in `effects`.
    public var importedThemes: [Theme] = []
    /// Display styles the user imported, offered after `SpectrumStyle.presets`.
    public var importedStyles: [NamedStyle] = []
    /// Look for a new release at launch and once a day. Nothing installs until the user picks it.
    public var checksForUpdates: Bool = true

    public static let `default`: DeckConfig = {
        var config = DeckConfig(
            source: .system, theme: Theme.presets[0],
            layout: [PlacedElement(element: .spectrum(.headUnit), rect: .full)],
            frame: nil, opacity: 1, alwaysOnTop: true, clickThrough: false, background: .off,
            orientation: .up, frameRate: .smooth, effects: .default, lookAdjustments: [:],
            deckHidden: false, menuBarDisplay: .barsWhenHidden, menuBarWidth: .wide,
            showTrail: true, showSideMeters: false)
        config.showsFrequencyLabels = true
        return config
    }()

    /// The current theme's tweaks. Each theme keeps its own, so tuning one leaves the others as they were.
    /// Only a change from the theme's default is saved, so a retuned default reaches decks that never moved it.
    public var lookAdjustment: LookAdjustment {
        get { lookAdjustments[theme.name] ?? .themeDefault(for: theme) }
        set { lookAdjustments[theme.name] = newValue == .themeDefault(for: theme) ? nil : newValue }
    }

    /// Audio capture runs while something shows the bars: the deck, or the live menu bar icon.
    public var needsAudio: Bool { !deckHidden || menuBarDisplay != .icon }

    /// The menu bar icon shows live bars right now.
    public var menuBarShowsBars: Bool {
        switch menuBarDisplay {
        case .icon: false
        case .barsWhenHidden: deckHidden
        case .bars: true
        }
    }

    /// The theme with the user's look tweaks applied. This is what gets drawn.
    public var displayTheme: Theme { theme.adjusted(lookAdjustment) }

    /// The switches that change what `DeckScene` draws.
    public var options: DeckOptions {
        DeckOptions(background: background, trail: showTrail, sideMeters: showSideMeters, gradient: gradient)
    }

    /// Share of the deck's height the label strip takes. The spectrum fills the rest.
    public static let labelStripHeight = 0.13

    /// Turning labels on splits the deck into the spectrum above and the label strip below.
    /// Turning them off gives the spectrum the whole deck again.
    public var showsFrequencyLabels: Bool {
        get { layout.contains { $0.element == .frequencyLabels } }
        set {
            guard newValue != showsFrequencyLabels else { return }
            let style = spectrumStyle, h = Self.labelStripHeight
            layout = newValue
                ? [PlacedElement(element: .spectrum(style), rect: UnitRect(x: 0, y: h, width: 1, height: 1 - h)),
                   PlacedElement(element: .frequencyLabels, rect: UnitRect(x: 0, y: 0, width: 1, height: h))]
                : [PlacedElement(element: .spectrum(style), rect: .full)]
        }
    }

    /// The first spectrum element's style, as saved. `drawnSpectrumStyle` is what the deck shows at its size.
    /// Setting it restyles every spectrum on the deck.
    public var spectrumStyle: SpectrumStyle {
        get {
            for placed in layout { if case .spectrum(let style) = placed.element { return style } }
            return .headUnit
        }
        set {
            layout = layout.map { placed in
                guard case .spectrum = placed.element else { return placed }
                return PlacedElement(element: .spectrum(newValue), rect: placed.rect)
            }
        }
    }

    /// Every theme on offer: the presets, then the imported ones.
    public var themes: [Theme] { Theme.presets + importedThemes }

    /// Every display style on offer: the presets, then the imported ones.
    public var styles: [NamedStyle] { SpectrumStyle.presets + importedStyles }

    /// The window's size against Medium's, in the deck's own unrotated space: across the bands and up the bars.
    /// A deck that has never been moved opens at Medium.
    public var sizeAgainstMedium: (across: Double, up: Double) {
        guard let frame else { return (1, 1) }
        let medium = DeckSize.medium.dimensions(for: orientation)
        let (x, y) = (frame.width / medium.width, frame.height / medium.height)
        return orientation.isVertical ? (y, x) : (x, y)
    }

    /// The layout as drawn: each spectrum's grid fitted to the window's size (`GridDensity`).
    public var drawnLayout: [PlacedElement] {
        let size = sizeAgainstMedium
        return layout.map { placed in
            guard case .spectrum(let style) = placed.element else { return placed }
            return PlacedElement(element: .spectrum(style.fitted(across: size.across, up: size.up)), rect: placed.rect)
        }
    }

    /// The style the audio analyzer should use: the first spectrum's, fitted to the window's size.
    public var drawnSpectrumStyle: SpectrumStyle {
        let size = sizeAgainstMedium
        return spectrumStyle.fitted(across: size.across, up: size.up)
    }
}

extension DeckConfig {
    /// Fields added after a deck was saved take their default, so new features never reset saved decks.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DeckConfig.default
        source = try c.decodeIfPresent(AudioSource.self, forKey: .source) ?? d.source
        theme = try c.decodeIfPresent(Theme.self, forKey: .theme) ?? d.theme
        layout = try c.decodeIfPresent([PlacedElement].self, forKey: .layout) ?? d.layout
        frame = try c.decodeIfPresent(WindowFrame.self, forKey: .frame)
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? d.opacity
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? d.alwaysOnTop
        clickThrough = try c.decodeIfPresent(Bool.self, forKey: .clickThrough) ?? d.clickThrough
        // Before there was a choice, the background was on or off, and on drew the panel.
        let legacy = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Bool.self, forKey: .showBackground)
        background = try c.decodeIfPresent(DeckBackground.self, forKey: .background)
            ?? legacy.map { $0 ? .panel : .off } ?? d.background
        orientation = try c.decodeIfPresent(Orientation.self, forKey: .orientation) ?? d.orientation
        frameRate = try c.decodeIfPresent(FrameRate.self, forKey: .frameRate) ?? d.frameRate
        effects = try c.decodeIfPresent(EffectSettings.self, forKey: .effects) ?? d.effects
        lookAdjustments = try c.decodeIfPresent([String: LookAdjustment].self, forKey: .lookAdjustments) ?? d.lookAdjustments
        deckHidden = try c.decodeIfPresent(Bool.self, forKey: .deckHidden) ?? d.deckHidden
        menuBarDisplay = try c.decodeIfPresent(MenuBarDisplay.self, forKey: .menuBarDisplay) ?? d.menuBarDisplay
        menuBarWidth = try c.decodeIfPresent(MenuBarWidth.self, forKey: .menuBarWidth) ?? d.menuBarWidth
        showTrail = try c.decodeIfPresent(Bool.self, forKey: .showTrail) ?? d.showTrail
        showSideMeters = try c.decodeIfPresent(Bool.self, forKey: .showSideMeters) ?? d.showSideMeters
        gradient = try c.decodeIfPresent(Bool.self, forKey: .gradient) ?? d.gradient
        importedThemes = try c.decodeIfPresent([Theme].self, forKey: .importedThemes) ?? d.importedThemes
        importedStyles = try c.decodeIfPresent([NamedStyle].self, forKey: .importedStyles) ?? d.importedStyles
        checksForUpdates = try c.decodeIfPresent(Bool.self, forKey: .checksForUpdates) ?? d.checksForUpdates
        // Before tweaks were per theme, one tweak applied to every theme. It now belongs to the saved theme.
        if let shared = try decoder.container(keyedBy: LegacyKeys.self)
            .decodeIfPresent(LookAdjustment.self, forKey: .lookAdjustment), lookAdjustments.isEmpty {
            lookAdjustment = shared
        }
    }

    private enum LegacyKeys: String, CodingKey { case lookAdjustment, showBackground }
}

/// What the deck draws behind the bars.
public enum DeckBackground: String, Hashable, Codable, Sendable, CaseIterable {
    /// Only the lit segments float over the desktop.
    case off
    /// The faint unlit grid too, with the desktop showing between its segments.
    case grid
    /// The unlit grid on the theme's dark glass panel, shaped like the floor.
    case panel

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .grid: "Unlit Cells"
        case .panel: "Panel"
        }
    }
}

/// The deck's on-off choices that change what is drawn.
public struct DeckOptions: Hashable, Sendable {
    public var background: DeckBackground
    public var trail: Bool
    public var sideMeters: Bool
    public var gradient: Bool

    public init(background: DeckBackground, trail: Bool, sideMeters: Bool, gradient: Bool = false) {
        (self.background, self.trail, self.sideMeters, self.gradient) = (background, trail, sideMeters, gradient)
    }

    /// The unlit grid draws with either background.
    public var showsGrid: Bool { background != .off }

    public static let plain = DeckOptions(background: .off, trail: false, sideMeters: false)
}

/// What the menu bar item shows.
public enum MenuBarDisplay: String, Hashable, Codable, Sendable, CaseIterable {
    /// The plain icon.
    case icon
    /// Live bars while the deck is hidden, the plain icon while it shows.
    case barsWhenHidden
    /// Live bars all the time.
    case bars
}

/// How wide the live menu bar meter is. A full menu bar hides icons that don't fit, so wider costs room.
public enum MenuBarWidth: String, Hashable, Codable, Sendable, CaseIterable {
    case compact, wide, extraWide

    public var columns: Int {
        switch self {
        case .compact: 7
        case .wide: 16
        case .extraWide: 32
        }
    }

    public var displayName: String {
        switch self {
        case .compact: "Compact"
        case .wide: "Wide"
        case .extraWide: "Extra Wide"
        }
    }
}

/// The small meter in the menu bar: the spectrum folded into a few columns.
public enum MiniMeter {
    public struct Column: Hashable, Sendable {
        /// Lit rows from the bottom.
        public var lit: Int
        /// The row holding the peak cap, or nil when there is none.
        public var peak: Int?
    }

    /// Each column shows the loudest band in its share of the spectrum.
    public static func columns(_ frame: SpectrumFrame, count: Int, rows: Int) -> [Column] {
        let n = frame.levels.count
        return (0..<count).map { c in
            let lo = c * n / count, hi = max(lo + 1, (c + 1) * n / count)
            guard lo < n else { return Column(lit: 0, peak: nil) }
            let level = frame.levels[lo..<min(hi, n)].max() ?? 0
            let peak = frame.peaks[lo..<min(hi, n)].max() ?? 0
            let lit = min(rows, Int((level * Float(rows)).rounded()))
            return Column(lit: lit, peak: peak > 0.02 ? min(rows - 1, max(lit, Int(peak * Float(rows)))) : nil)
        }
    }
}
