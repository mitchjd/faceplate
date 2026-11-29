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

    public mutating func update(layout: [PlacedElement], orientation: Orientation, theme: Theme, showGhost: Bool,
                                frame: SpectrumFrame, effect: ActiveEffect?, dt: Double) {
        if grids.count != layout.count { grids = Array(repeating: CellGrid(), count: layout.count) }
        // Labels line up with the first spectrum's bands.
        let labelStyle = layout.lazy.compactMap { if case .spectrum(let s) = $0.element { s } else { nil } }.first ?? .headUnit
        items = layout.indices.map { i in
            let viewport = orientation.apply(to: layout[i].rect)
            switch layout[i].element {
            case .spectrum(let style):
                grids[i].update(frame, effect: effect, style: style, theme: theme, showGhost: showGhost, dt: dt)
                return DrawItem(viewport: viewport, content: .cells(grids[i].cells, tilt: style.tilt))
            case .frequencyLabels:
                return DrawItem(viewport: viewport, content: .labels(FrequencyLabels.labels(for: labelStyle)))
            }
        }
    }
}

/// What every segment of one spectrum shows: audio level, peak cap, effect accent, afterglow, and the unlit grid.
public struct CellGrid: Sendable {
    /// Each segment's current color, with alpha as brightness.
    private var glow: [RGBA] = []
    private var bands = 0, rows = 0
    public private(set) var cells: [LitCell] = []

    public init() {}

    /// Cells an effect lights take its accent color, over whatever the audio drew there.
    /// `showGhost` adds the unlit grid. Without a background it would read as a grey smear over the desktop.
    public mutating func update(_ frame: SpectrumFrame, effect: ActiveEffect?, style: SpectrumStyle, theme: Theme,
                                showGhost: Bool, dt: Double) {
        let bands = min(style.bands, frame.levels.count), rows = style.rows
        if (bands, rows) != (self.bands, self.rows) {
            (self.bands, self.rows) = (bands, rows)
            glow = Array(repeating: .off, count: bands * rows)
        }
        let accents = [theme.accents.first ?? theme.peak, theme.accents.last ?? theme.peak]
        let fade = theme.look.afterglow > 0 ? Float(exp(-dt / theme.look.afterglow)) : 0
        let halfGapX = Float(style.gapX / 2), halfGapY = Float(style.gapY / 2)
        cells.removeAll(keepingCapacity: true)

        for b in 0..<bands {
            let litRows = Int((frame.levels[b] * Float(rows)).rounded())
            let peakRow = frame.peaks[b] > 0.02 ? min(rows - 1, max(litRows, Int(frame.peaks[b] * Float(rows)))) : -1
            let u0 = (Float(b) + halfGapX) / Float(bands), u1 = (Float(b) + 1 - halfGapX) / Float(bands)
            for r in 0..<rows {
                let accent = effect.map { EffectPattern.accent($0, band: b, row: r, bands: bands, rows: rows) } ?? 0
                let target = accent > 0 ? accents[accent - 1] : r == peakRow ? theme.peak : r < litRows ? theme.lit : .off

                // A segment lights instantly and fades slowly, like a real backlit display.
                let i = b * rows + r
                if target.a > 0 {
                    glow[i] = target
                } else if glow[i].a > 0 {
                    glow[i].a *= fade
                    if glow[i].a < 0.02 { glow[i] = .off }
                }

                let color = showGhost && glow[i].a < theme.ghost.a ? theme.ghost : glow[i]
                guard color.a > 0 else { continue }
                let v0 = (Float(r) + halfGapY) / Float(rows), v1 = (Float(r) + 1 - halfGapY) / Float(rows)
                cells.append(LitCell(u0: u0, v0: v0, u1: u1, v1: v1, color: color))
            }
        }
    }
}

extension RGBA {
    static let off = RGBA(0, 0, 0, 0)
}
