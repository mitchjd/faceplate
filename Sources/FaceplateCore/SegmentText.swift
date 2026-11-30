import Foundation

/// A 5×7 dot-matrix font, like a head unit's character display, for text drawn in segments on the floor:
/// the clock, track titles and the logo intro. Text is lit cells like everything else, so every platform
/// draws it with no new renderer.
public enum SegmentFont {
    public static let height = 7

    /// The text as columns of dots, left to right. Bit 0 of a column is the top row. Letters are upper-cased
    /// and accents dropped. Characters the font lacks are left out.
    public static func columns(_ text: String) -> [UInt8] {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .uppercased()
        var out: [UInt8] = []
        var space = false
        for ch in folded {
            // One space however many there are, and none at either end.
            if ch.isWhitespace {
                space = !out.isEmpty
                continue
            }
            guard let rows = glyphs[ch] else { continue }
            if space { out += [0, 0] }
            space = false
            var cols = (0..<5).map { x -> UInt8 in
                var mask: UInt8 = 0
                for (y, row) in rows.enumerated() where row & (16 >> x) != 0 { mask |= 1 << y }
                return mask
            }
            // Letters and digits keep their full width. Punctuation is trimmed to its dots.
            if !(ch.isLetter || ch.isNumber) {
                while cols.count > 1, cols.first == 0 { cols.removeFirst() }
                while cols.count > 1, cols.last == 0 { cols.removeLast() }
            }
            out += cols + [0]
        }
        while out.last == 0 { out.removeLast() }
        return out
    }

    /// Each glyph's rows from the top, with bit 4 the leftmost dot.
    static let glyphs: [Character: [UInt8]] = [
        "A": [14, 17, 17, 17, 31, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30], "C": [14, 17, 16, 16, 16, 17, 14],
        "D": [28, 18, 17, 17, 17, 18, 28], "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
        "G": [14, 17, 16, 23, 17, 17, 15], "H": [17, 17, 17, 31, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14],
        "J": [7, 2, 2, 2, 2, 18, 12], "K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31],
        "M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 17, 25, 21, 19, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14],
        "P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
        "S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4], "U": [17, 17, 17, 17, 17, 17, 14],
        "V": [17, 17, 17, 17, 17, 10, 4], "W": [17, 17, 17, 21, 21, 21, 10], "X": [17, 17, 10, 4, 10, 17, 17],
        "Y": [17, 17, 17, 10, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31],
        "0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 2, 4, 8, 31],
        "3": [31, 2, 4, 2, 1, 17, 14], "4": [2, 6, 10, 18, 31, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14],
        "6": [6, 8, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8], "8": [14, 17, 17, 14, 17, 17, 14],
        "9": [14, 17, 17, 15, 1, 2, 12],
        ":": [0, 12, 12, 0, 12, 12, 0], "-": [0, 0, 0, 14, 0, 0, 0], ".": [0, 0, 0, 0, 0, 12, 12],
        ",": [0, 0, 0, 0, 12, 4, 8], "'": [12, 4, 8, 0, 0, 0, 0], "’": [12, 4, 8, 0, 0, 0, 0],
        "!": [4, 4, 4, 4, 4, 0, 4], "?": [14, 17, 1, 2, 4, 0, 4], "&": [12, 18, 20, 8, 21, 18, 13],
        "/": [0, 1, 2, 4, 8, 16, 0], "(": [2, 4, 8, 8, 8, 4, 2], ")": [8, 4, 2, 2, 2, 4, 8],
        "+": [0, 4, 4, 31, 4, 4, 0], "#": [10, 10, 31, 10, 31, 10, 10], "\"": [10, 10, 0, 0, 0, 0, 0],
        "*": [0, 4, 21, 14, 21, 4, 0], "·": [0, 0, 0, 12, 12, 0, 0], "–": [0, 0, 0, 31, 0, 0, 0],
        "—": [0, 0, 0, 31, 0, 0, 0],
    ]
}

/// Where text sits on the floor, and which cells it lights.
enum SegmentText {
    static let logo = SegmentFont.columns("FACEPLATE")

    /// Dots are a whole number of segments: one per band on a Medium deck, more on a finer grid. Text stands
    /// about three quarters of the floor's depth.
    static func scale(bands: Int, rows: Int) -> (x: Int, y: Int) {
        (max(1, bands / 32), max(1, rows * 3 / 4 / SegmentFont.height))
    }

    /// `scroll` moves the text in from the right edge to out past the left over the effect. Otherwise it sits
    /// in the middle.
    static func ink(_ columns: [UInt8], progress p: Double, scroll: Bool, band: Int, row: Int, bands: Int, rows: Int) -> EffectInk {
        guard !columns.isEmpty else { return .off }
        let (sx, sy) = scale(bands: bands, rows: rows)
        let width = columns.count * sx
        let left = scroll ? Int(((1 - p) * Double(bands + width)).rounded(.down)) - width : (bands - width) / 2
        let base = (rows - SegmentFont.height * sy) / 2
        guard band >= left, row >= base else { return .off }
        let col = (band - left) / sx, dot = SegmentFont.height - 1 - (row - base) / sy
        guard col < columns.count, dot >= 0 else { return .off }
        return columns[col] & (1 << dot) != 0 ? .lit : .off
    }

    /// Seconds to scroll text of this many columns across a Medium deck at a readable pace.
    static func scrollTime(columns: Int) -> Double { Double(32 + columns) / 20 }
}

/// The clock that shows while nothing plays.
public enum ClockStyle: String, Hashable, Codable, Sendable, CaseIterable {
    case off, twelveHour, twentyFourHour

    /// What the system's region settings use.
    public static var systemDefault: ClockStyle {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? ""
        return format.contains("a") ? .twelveHour : .twentyFourHour
    }

    /// Hours and minutes, such as 9:05 or 21:05.
    public func text(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let (h, m) = (parts.hour ?? 0, parts.minute ?? 0)
        let hour = self == .twelveHour ? (h % 12 == 0 ? 12 : h % 12) : h
        return "\(self == .twentyFourHour && hour < 10 ? "0" : "")\(hour):\(m < 10 ? "0" : "")\(m)"
    }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .twelveHour: "12-Hour"
        case .twentyFourHour: "24-Hour"
        }
    }
}

/// How long the deck waits in silence before demo mode starts cycling through effects.
public enum DemoDelay: String, Hashable, Codable, Sendable, CaseIterable {
    case off, halfMinute, twoMinutes, tenMinutes

    public var seconds: Double? {
        switch self {
        case .off: nil
        case .halfMinute: 30
        case .twoMinutes: 120
        case .tenMinutes: 600
        }
    }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .halfMinute: "After 30 s of Silence"
        case .twoMinutes: "After 2 min of Silence"
        case .tenMinutes: "After 10 min of Silence"
        }
    }
}

/// How the clock changes, like a head unit's display: a new minute rolls the changed digits up, odometer style,
/// and the clock arriving decodes in from flickering dots, settling from left to right.
enum ClockTransition {
    static let rollTime = 0.7
    static let decodeTime = 1.0
    /// The rightmost digit starts rolling first, and the leftmost this much of the roll later.
    static let rollStagger = 0.3

    static func ink(_ e: ActiveEffect, band: Int, row: Int, bands: Int, rows: Int) -> EffectInk {
        let t = e.transition
        guard t < 1 else {
            return SegmentText.ink(e.columns, progress: 0, scroll: false, band: band, row: row, bands: bands, rows: rows)
        }
        let (sx, sy) = SegmentText.scale(bands: bands, rows: rows)
        let height = SegmentFont.height * sy
        let base = (rows - height) / 2
        // Segment rows down from the top of the text.
        let down = height - 1 - (row - base)
        guard row >= base, down >= 0 else { return .off }

        /// The column of `columns` under this band, centred as the clock is, or nil outside the text.
        func column(_ columns: [UInt8]) -> (index: Int, dots: UInt8)? {
            let left = (bands - columns.count * sx) / 2
            guard band >= left, (band - left) / sx < columns.count else { return nil }
            return ((band - left) / sx, columns[(band - left) / sx])
        }
        func lit(_ dots: UInt8?, _ down: Int) -> Bool {
            guard let dots, down >= 0, down < height else { return false }
            return dots & (1 << (down / sy)) != 0
        }

        let now = column(e.columns)
        if let previous = e.previousColumns {
            let before = column(previous)
            // Digits that didn't change stay still.
            if before?.dots == now?.dots { return lit(now?.dots, down) ? .lit : .off }
            let width = max(1, e.columns.count * sx)
            let u = min(1, max(0, Double(band - (bands - width) / 2) / Double(width)))
            let q = min(1, max(0, (t - rollStagger * (1 - u)) / (1 - rollStagger)))
            // Old digit, a blank dot row, then the new digit, sliding up through the window.
            let offset = Int((q * q * (3 - 2 * q) * Double(height + sy)).rounded())
            let slot = down + offset
            if slot < height { return lit(before?.dots, slot) ? .lit : .off }
            return lit(now?.dots, slot - height - sy) ? .lit : .off
        }

        // Decoding: each column flickers in the accent color until its turn to settle.
        guard let now else { return .off }
        let settle = 0.25 + 0.65 * Double(now.index) / Double(max(1, e.columns.count))
        if t >= settle { return lit(now.dots, down) ? .lit : .off }
        let tick = UInt64(t * 24)
        var h = SplitMix64(seed: e.seed ^ UInt64(band) &* 0x9E37_79B1 ^ UInt64(row) &* 0x85EB_CA6B ^ tick &* 0xC2B2_AE35)
        // The noise thickens toward the digit it becomes, so the time seems to resolve out of it.
        let density = lit(now.dots, down) ? 0.25 + 0.6 * t / settle : 0.3 * (1 - t / settle)
        return Double(h.next() % 10_000) / 10_000 < density ? .accent1 : .off
    }
}
