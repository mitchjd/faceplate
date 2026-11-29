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

    public static let headUnit = SpectrumStyle(
        bands: 32, rows: 20, tilt: 0.45, minHz: 40, maxHz: 16_000, floorDB: -60,
        attackTime: 0.02, decayPerSecond: 1.6, peakHold: 0.6, peakFallPerSecond: 0.8, gapX: 0.22, gapY: 0.3)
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
    }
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
    /// Strength of the reflection sheen and edge shading on the panel. Only drawn with the background on.
    public var glass: Float

    public init(bloom: Float, bloomRadius: Float, cornerRadius: Float, hotCore: Float,
                afterglow: Double, scanlines: Float, glass: Float) {
        (self.bloom, self.bloomRadius, self.cornerRadius) = (bloom, bloomRadius, cornerRadius)
        (self.hotCore, self.afterglow, self.scanlines, self.glass) = (hotCore, afterglow, scanlines, glass)
    }

    public static let headUnit = Look(bloom: 0.75, bloomRadius: 12, cornerRadius: 0.25, hotCore: 0.18,
                                      afterglow: 0.12, scanlines: 0.08, glass: 0.6)
    /// Vacuum fluorescent displays glow softer and fade slower than an LCD.
    public static let vfd = Look(bloom: 1.0, bloomRadius: 14, cornerRadius: 0.45, hotCore: 0.3,
                                 afterglow: 0.2, scanlines: 0.06, glass: 0.45)
}

public struct Theme: Hashable, Codable, Sendable {
    public var name: String
    public var lit: RGBA
    public var peak: RGBA
    /// Unlit cells, kept faintly visible like a real LCD.
    public var ghost: RGBA
    public var background: RGBA
    /// Each lit segment's own tight halo. `look.bloom` adds the wide one.
    public var glow: Float
    /// Two colors for effects, picked to stand apart from the audio bars.
    public var accents: [RGBA]
    public var look: Look

    public static let presets: [Theme] = [
        Theme(name: "Head Unit", lit: RGBA(0.05, 0.85, 1), peak: RGBA(1, 0.18, 0.12), ghost: RGBA(0.05, 0.85, 1, 0.07),
              background: RGBA(0.03, 0.03, 0.03), glow: 0.45, accents: [RGBA(1, 0.55, 0.1), RGBA(1, 0.2, 0.6)], look: .headUnit),
        Theme(name: "Amber VFD", lit: RGBA(1, 0.62, 0.1), peak: RGBA(1, 0.9, 0.6), ghost: RGBA(1, 0.62, 0.1, 0.07),
              background: RGBA(0.03, 0.02, 0.01), glow: 0.5, accents: [RGBA(0.3, 0.85, 1), RGBA(1, 1, 0.92)], look: .vfd),
        Theme(name: "Green VFD", lit: RGBA(0.3, 1, 0.75), peak: RGBA(0.85, 1, 0.9), ghost: RGBA(0.3, 1, 0.75, 0.07),
              background: RGBA(0.01, 0.03, 0.02), glow: 0.5, accents: [RGBA(1, 0.65, 0.15), RGBA(1, 1, 0.92)], look: .vfd),
        Theme(name: "Magenta", lit: RGBA(1, 0.25, 0.85), peak: RGBA(0.35, 0.9, 1), ghost: RGBA(1, 0.25, 0.85, 0.07),
              background: RGBA(0.03, 0.01, 0.03), glow: 0.45, accents: [RGBA(0.3, 0.9, 1), RGBA(1, 0.9, 0.2)], look: .headUnit),
    ]
}

extension Theme {
    /// Older saved themes lack accents and a look. They take the preset's by name, or fallbacks.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decode(String.self, forKey: .name)
        let peak = try c.decode(RGBA.self, forKey: .peak)
        let preset = Theme.presets.first { $0.name == name }
        self.name = name
        self.peak = peak
        lit = try c.decode(RGBA.self, forKey: .lit)
        ghost = try c.decode(RGBA.self, forKey: .ghost)
        background = try c.decode(RGBA.self, forKey: .background)
        glow = try c.decode(Float.self, forKey: .glow)
        accents = try c.decodeIfPresent([RGBA].self, forKey: .accents) ?? preset?.accents ?? [peak, peak]
        look = try c.decodeIfPresent(Look.self, forKey: .look) ?? preset?.look ?? .headUnit
    }
}

/// One analysis result. Every array has one value per band, in 0...1.
public struct SpectrumFrame: Sendable, Equatable {
    public var levels: [Float]
    public var peaks: [Float]
    public static func silent(bands: Int) -> SpectrumFrame {
        SpectrumFrame(levels: Array(repeating: 0, count: bands), peaks: Array(repeating: 0, count: bands))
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
public enum DeckSize: String, CaseIterable, Sendable {
    case small, medium, large

    public var displayName: String { rawValue.capitalized }

    public func dimensions(for orientation: Orientation) -> (width: Double, height: Double) {
        let (w, h): (Double, Double) = switch self {
        case .small: (400, 135)
        case .medium: (600, 200)
        case .large: (900, 300)
        }
        return orientation.isVertical ? (h, w) : (w, h)
    }
}

public enum FrameRate: Int, Hashable, Codable, Sendable, CaseIterable {
    case smooth = 60
    case batterySaver = 30
}

/// The user's tweaks on top of the theme's look. Each value multiplies the theme's own, so 1 changes nothing
/// and switching themes keeps the tweak.
public struct LookAdjustment: Hashable, Codable, Sendable {
    /// Scales both the wide bloom and each segment's own halo.
    public var glow: Double
    public var afterglow: Double
    public var scanlines: Double

    public init(glow: Double, afterglow: Double, scanlines: Double) {
        (self.glow, self.afterglow, self.scanlines) = (glow, afterglow, scanlines)
    }

    public static let none = LookAdjustment(glow: 1, afterglow: 1, scanlines: 1)
}

extension Theme {
    public func adjusted(_ a: LookAdjustment) -> Theme {
        var t = self
        t.glow *= Float(a.glow)
        t.look.bloom *= Float(a.glow)
        t.look.afterglow *= a.afterglow
        t.look.scanlines *= Float(a.scanlines)
        return t
    }
}

/// Where frequency labels sit along the front edge of the spectrum floor.
public enum FrequencyLabels {
    public static let candidates: [Double] = [60, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// Each label's text and position, with u from 0 at the first band to 1 at the last. Labels sit at the
    /// centre of the band that holds their frequency. One closer than `minSpacing` to the previous label is dropped.
    public static func labels(for style: SpectrumStyle, minSpacing: Double = 0.08) -> [(text: String, u: Double)] {
        let span = log(style.maxHz / style.minHz)
        var out: [(text: String, u: Double)] = []
        for f in candidates where f >= style.minHz && f <= style.maxHz {
            let band = min(style.bands - 1, Int(Double(style.bands) * log(f / style.minHz) / span))
            let u = (Double(band) + 0.5) / Double(style.bands)
            if let last = out.last, u - last.u < minSpacing { continue }
            out.append((f >= 1000 ? "\(Int(f / 1000))K" : "\(Int(f))", u))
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
    /// On: the theme's background panel and the faint unlit grid are drawn too.
    public var showBackground: Bool
    public var orientation: Orientation
    public var frameRate: FrameRate
    public var effects: EffectSettings
    public var lookAdjustment: LookAdjustment

    public static let `default`: DeckConfig = {
        var config = DeckConfig(
            source: .system, theme: Theme.presets[0],
            layout: [PlacedElement(element: .spectrum(.headUnit), rect: .full)],
            frame: nil, opacity: 1, alwaysOnTop: true, clickThrough: false, showBackground: false,
            orientation: .up, frameRate: .smooth, effects: .default, lookAdjustment: .none)
        config.showsFrequencyLabels = true
        return config
    }()

    /// The theme with the user's look tweaks applied. This is what gets drawn.
    public var displayTheme: Theme { theme.adjusted(lookAdjustment) }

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

    /// The style the audio analyzer should use: the first spectrum element's.
    public var spectrumStyle: SpectrumStyle {
        for placed in layout { if case .spectrum(let style) = placed.element { return style } }
        return .headUnit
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
        showBackground = try c.decodeIfPresent(Bool.self, forKey: .showBackground) ?? d.showBackground
        orientation = try c.decodeIfPresent(Orientation.self, forKey: .orientation) ?? d.orientation
        frameRate = try c.decodeIfPresent(FrameRate.self, forKey: .frameRate) ?? d.frameRate
        effects = try c.decodeIfPresent(EffectSettings.self, forKey: .effects) ?? d.effects
        lookAdjustment = try c.decodeIfPresent(LookAdjustment.self, forKey: .lookAdjustment) ?? d.lookAdjustment
    }
}
