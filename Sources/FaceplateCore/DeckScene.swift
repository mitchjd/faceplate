import Foundation


/// What a deck shows in one frame, as drawing instructions. Every platform's renderer draws these and
/// decides nothing itself, so the Mac and Windows decks show the same picture from the same code.
public struct DrawItem: Equatable, Sendable {
    /// Where on the deck the item goes, already turned for the orientation. 0...1, origin at the bottom left.
    public var viewport: UnitRect
    public var content: Content

    public enum Content: Equatable, Sendable {
        /// Segments on the perspective floor. `tilt` shapes the floor, as in `SpectrumStyle`.
        case cells([LitCell], tilt: Double)
        /// Text along the floor's front edge, laid out in the deck's own unrotated space.
        case labels([FrequencyLabel])
    }
}

/// One segment to draw.
public struct LitCell: Hashable, Sendable {
    /// Corners in the spectrum's own space: u runs across, v runs up, both 0...1.
    public var u0, v0, u1, v1: Float
    /// Alpha is brightness. Below 0.3 the segment is the faint unlit grid, which gets no hot centre.
    public var color: RGBA
}

/// Turns each frame's audio and effect into draw items. It holds the state that outlives a frame:
/// the afterglow of every segment.
public struct DeckScene: Sendable {
    private var grids: [CellGrid] = []
    public private(set) var items: [DrawItem] = []

    public init() {}

    public mutating func update(layout: [PlacedElement], orientation: Orientation, theme: Theme, options: DeckOptions,
                                frame: SpectrumFrame, effect: ActiveEffect?, dt: Double) {
        if grids.count != layout.count { grids = Array(repeating: CellGrid(), count: layout.count) }
        // Labels line up with the first spectrum's bands, which side meters push inward.
        let labelStyle = layout.lazy.compactMap { if case .spectrum(let s) = $0.element { s } else { nil } }.first ?? .headUnit
        let inset = options.sideMeters ? SideMeters.inset : 0
        items = layout.indices.map { i in
            let viewport = orientation.apply(to: layout[i].rect)
            switch layout[i].element {
            case .spectrum(let style):
                grids[i].update(frame, effect: effect, style: style, theme: theme, options: options, dt: dt)
                return DrawItem(viewport: viewport, content: .cells(grids[i].cells, tilt: style.tilt))
            case .frequencyLabels:
                let labels = FrequencyLabels.labels(for: labelStyle).map { label in
                    FrequencyLabel(text: label.text, u: SideMeters.squeeze(label.u, inset: inset))
                }
                return DrawItem(viewport: viewport, content: .labels(labels))
            }
        }
    }
}

/// Level ladders up both sides of the floor, made of segments like the bars.
public enum SideMeters {
    /// Share of the floor's width each side gives up. The bands move inward to make room.
    public static let inset = 0.065
    /// A meter's width, as a share of the floor's.
    static let width = 0.03
    /// Rows above these shares of the height take the second and third meter colors.
    static let loud = 0.6, hot = 0.85

    /// Maps a position across the bands to its place on a floor with `inset` taken from both sides.
    public static func squeeze(_ u: Double, inset: Double) -> Double { inset + u * (1 - 2 * inset) }

    /// The left meter shows the low half of the spectrum, the right the high half. Mean levels sit well below
    /// single bands, so they're boosted to use the meter's height.
    public static func levels(_ frame: SpectrumFrame, bands: Int) -> (left: Float, right: Float) {
        let half = max(1, bands / 2)
        func mean(_ r: Range<Int>) -> Float { r.isEmpty ? 0 : frame.levels[r].reduce(0, +) / Float(r.count) }
        return (min(1, mean(0..<half) * 1.4), min(1, mean(half..<bands) * 1.4))
    }

    static func color(row: Int, rows: Int, theme: Theme) -> RGBA {
        let share = (Double(row) + 0.5) / Double(rows)
        let index = share >= hot ? 2 : share >= loud ? 1 : 0
        return theme.meter.isEmpty ? theme.lit : theme.meter[min(index, theme.meter.count - 1)]
    }
}

/// What every segment of one spectrum shows: audio level, peak cap, bass trail, effect, afterglow, the unlit grid,
/// and the side meters.
public struct CellGrid: Sendable {
    /// Each segment's current color, with alpha as brightness. The two side meters are the last two columns.
    private var glow: [RGBA] = []
    private var bands = 0, rows = 0
    public private(set) var cells: [LitCell] = []

    public init() {}

    /// Most effects draw over the audio. Scene pictures draw behind it. With either background, the unlit grid
    /// shows, brightest at the front and dimmer toward the back.
    public mutating func update(_ frame: SpectrumFrame, effect: ActiveEffect?, style: SpectrumStyle, theme: Theme,
                                options: DeckOptions, dt: Double) {
        let bands = min(style.bands, frame.levels.count), rows = style.rows
        if (bands, rows) != (self.bands, self.rows) {
            (self.bands, self.rows) = (bands, rows)
            glow = Array(repeating: .off, count: (bands + 2) * rows)
        }
        let fade = theme.look.afterglow > 0 && effect?.kind.isText != true ? Float(exp(-dt / theme.look.afterglow)) : 0
        // Audio segments go dark once they fade below a lit segment's brightness, as a display's do. A white peak
        // cap would otherwise trail grey cells as it falls. Effects fade all the way, which their sweeps need.
        let fadeEnd: Float = effect == nil ? 0.3 : 0.02
        let ghostBoost: Float = options.background == .grid ? Self.bareGridBoost : 1
        let shade = { (color: RGBA, row: Int) in options.gradient ? theme.shaded(color, row: row, rows: rows) : color }
        let halfGapX = Float(style.gapX / 2), halfGapY = Float(style.gapY / 2)
        let inset = options.sideMeters ? SideMeters.inset : 0
        let squeeze = { (u: Double) in Float(SideMeters.squeeze(u, inset: inset)) }
        cells.removeAll(keepingCapacity: true)

        // One column: what each row should show, then the afterglow and unlit grid on top.
        func column(_ col: Int, u0: Float, u1: Float, target: (Int) -> RGBA) {
            for r in 0..<rows {
                let i = col * rows + r
                let t = target(r)
                // A segment lights instantly and fades slowly, like a real backlit display.
                if t.a > 0 {
                    glow[i] = t
                } else if glow[i].a > 0 {
                    glow[i].a *= fade
                    if glow[i].a < fadeEnd { glow[i] = .off }
                }
                var color = glow[i]
                if options.showsGrid {
                    var ghost = Self.ghost(theme.ghost, row: r, rows: rows)
                    ghost.a = min(Self.maxGhost, ghost.a * ghostBoost)
                    if color.a < ghost.a { color = ghost }
                }
                guard color.a > 0 else { continue }
                let v0 = (Float(r) + halfGapY) / Float(rows), v1 = (Float(r) + 1 - halfGapY) / Float(rows)
                cells.append(LitCell(u0: u0, v0: v0, u1: u1, v1: v1, color: color))
            }
        }

        for b in 0..<bands {
            let litRows = Int((frame.levels[b] * Float(rows)).rounded())
            let peakRow = frame.peaks[b] > 0.02 ? min(rows - 1, max(litRows, Int(frame.peaks[b] * Float(rows)))) : -1
            // One trail mark per band, under the peak cap. A mark lights the top segment of a bar at its height,
            // so it sits on the bass bars it came from. A mark below the first row is empty.
            let mark = options.trail && b < frame.trail.count ? frame.trail[b] * Float(rows) : 0
            let trailRow = mark >= 1 ? min(rows - 1, Int(mark.rounded()) - 1) : -1
            let u0 = squeeze((Double(b) + Double(halfGapX)) / Double(bands))
            let u1 = squeeze((Double(b) + 1 - Double(halfGapX)) / Double(bands))
            column(b, u0: u0, u1: u1) { r in
                let audio = r == peakRow ? shade(theme.peak, r)
                    : r == trailRow ? shade(theme.trail, r)
                    : r < litRows ? shade(theme.lit, r)
                    : .off
                guard let effect else { return audio }
                let ink = EffectPattern.accent(effect, band: b, row: r, bands: bands, rows: rows)
                if ink == .off { return effect.kind.hidesAudio ? .off : audio }
                if effect.kind.drawsBehindAudio && audio.a > 0 { return audio }
                return shade(Self.color(of: ink, theme: theme), r)
            }
        }

        if options.sideMeters {
            let hidden = effect?.kind.hidesAudio == true
            let (left, right) = hidden ? (0, 0) : SideMeters.levels(frame, bands: bands)
            let w = Float(SideMeters.width)
            for (col, level, u0) in [(bands, left, Float(0)), (bands + 1, right, Float(1) - w)] {
                let lit = Int((level * Float(rows)).rounded())
                column(col, u0: u0, u1: u0 + w) { r in r < lit ? SideMeters.color(row: r, rows: rows, theme: theme) : .off }
            }
        }
    }

    /// Without the dark panel behind it, the unlit grid draws this much stronger to stay visible on the desktop.
    static let bareGridBoost: Float = 1.8
    /// Renderers treat a segment at 0.3 alpha or more as lit.
    static let maxGhost: Float = 0.28

    static func ghost(_ ghost: RGBA, row: Int, rows: Int) -> RGBA {
        var g = ghost
        g.a *= 1 - 0.6 * Float(row) / Float(max(1, rows - 1))
        return g
    }

    static func color(of ink: EffectInk, theme: Theme) -> RGBA {
        switch ink {
        case .off: .off
        case .accent1: theme.accents.first ?? theme.peak
        case .accent2: theme.accents.last ?? theme.peak
        case .lit: theme.lit
        case .peak: theme.peak
        case .trail: theme.trail
        }
    }
}

extension RGBA {
    static let off = RGBA(0, 0, 0, 0)
}
