import Foundation

/// Themes, display styles and scene pictures in a file people can share: JSON, named like `Neon.faceplate.json`.
/// Every part is optional, and so is nearly every field: anything left out takes Head Unit's value, so a theme can
/// be as short as a name and a bar color. Colors are `"#RRGGBB"` or `"#RRGGBBAA"`, or `{"r": 1, "g": 0.5, "b": 0}`.
/// Values out of range are pulled into range, so a file can't make the deck unreadable or slow.
///
/// ```json
/// {
///   "faceplate": 1,
///   "themes": [{ "name": "Neon", "lit": "#FF3CC8", "peak": "#FFFFFF", "look": { "bloom": 0.9 } }],
///   "styles": [{ "name": "Wide", "bands": 48, "rows": 16 }],
///   "scenes": [{ "name": "Palms", "rows": ["..#....#..", ".###..###.", "##########"] }]
/// }
/// ```
public struct FaceplateFile: Hashable, Sendable {
    public var themes: [Theme]
    public var styles: [NamedStyle]
    public var scenes: [ScenePicture]

    public init(themes: [Theme] = [], styles: [NamedStyle] = [], scenes: [ScenePicture] = []) {
        (self.themes, self.styles, self.scenes) = (themes, styles, scenes)
    }

    public var isEmpty: Bool { themes.isEmpty && styles.isEmpty && scenes.isEmpty }

    /// The ending files are saved with. Open dialogs should accept any `.json`.
    public static let fileExtension = "faceplate.json"

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case notJSON
        case nothingToImport

        public var description: String {
            switch self {
            case .notJSON: "This isn't a Faceplate file. Faceplate files are JSON, like the ones the Export button saves."
            case .nothingToImport: "This file has no themes, styles or scene pictures in it."
            }
        }
    }

    /// The only way a shared file enters the app. A file holding a single theme, without the `themes` list
    /// around it, works too.
    public static func parse(_ data: Data) throws -> FaceplateFile {
        let body: Body
        do { body = try JSONDecoder().decode(Body.self, from: data) } catch { throw ParseError.notJSON }
        var file = FaceplateFile(themes: (body.themes ?? []).map(\.theme),
                                 styles: (body.styles ?? []).map(\.sanitized),
                                 scenes: (body.scenes ?? []).compactMap(\.sanitized))
        if file.isEmpty, body.themes == nil, let lone = body.lone { file.themes = [lone.theme] }
        guard !file.isEmpty else { throw ParseError.nothingToImport }
        return file
    }

    /// Readable JSON, with colors as hex.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Body(themes: themes.isEmpty ? nil : themes.map(ThemeFile.init),
                                       styles: styles.isEmpty ? nil : styles,
                                       scenes: scenes.isEmpty ? nil : scenes))
    }

    private struct Body: Codable {
        var faceplate = 1
        var themes: [ThemeFile]?
        var styles: [NamedStyle]?
        var scenes: [ScenePicture]?
        /// A file that is just one theme.
        var lone: ThemeFile?

        init(themes: [ThemeFile]?, styles: [NamedStyle]?, scenes: [ScenePicture]?) {
            (self.themes, self.styles, self.scenes) = (themes, styles, scenes)
        }

        private enum CodingKeys: String, CodingKey { case faceplate, themes, styles, scenes }
        private enum LoneKeys: String, CodingKey { case lit }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            themes = try c.decodeIfPresent([ThemeFile].self, forKey: .themes)
            styles = try c.decodeIfPresent([NamedStyle].self, forKey: .styles)
            scenes = try c.decodeIfPresent([ScenePicture].self, forKey: .scenes)
            if try decoder.container(keyedBy: LoneKeys.self).contains(.lit) { lone = try ThemeFile(from: decoder) }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(faceplate, forKey: .faceplate)
            try c.encodeIfPresent(themes, forKey: .themes)
            try c.encodeIfPresent(styles, forKey: .styles)
            try c.encodeIfPresent(scenes, forKey: .scenes)
        }
    }
}

/// A theme as shared files write it: hex colors, and any field may be missing. Saved settings keep using
/// `Theme`'s own coding.
private struct ThemeFile: Codable {
    var theme: Theme

    init(_ theme: Theme) { self.theme = theme }

    private enum Keys: String, CodingKey { case name, lit, litTop, peak, ghost, background, glow, accents, trail, meter, look }
    private enum LookKeys: String, CodingKey { case bloom, bloomRadius, cornerRadius, hotCore, afterglow, scanlines, glass }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let d = Theme.presets[0]
        let lit = try c.color(.lit) ?? d.lit
        let peak = try c.color(.peak) ?? d.peak
        var t = Theme(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                      lit: lit, peak: peak,
                      ghost: try c.color(.ghost) ?? RGBA(lit.r, lit.g, lit.b, 0.12),
                      background: try c.color(.background) ?? d.background,
                      glow: try c.decodeIfPresent(Float.self, forKey: .glow) ?? d.glow,
                      accents: try c.colors(.accents) ?? d.accents,
                      trail: try c.color(.trail) ?? d.trail,
                      meter: try c.colors(.meter) ?? Theme.defaultMeter,
                      litTop: try c.color(.litTop),
                      look: d.look)
        if c.contains(.look) {
            let l = try c.nestedContainer(keyedBy: LookKeys.self, forKey: .look)
            let h = Look.headUnit
            t.look = Look(bloom: try l.decodeIfPresent(Float.self, forKey: .bloom) ?? h.bloom,
                          bloomRadius: try l.decodeIfPresent(Float.self, forKey: .bloomRadius) ?? h.bloomRadius,
                          cornerRadius: try l.decodeIfPresent(Float.self, forKey: .cornerRadius) ?? h.cornerRadius,
                          hotCore: try l.decodeIfPresent(Float.self, forKey: .hotCore) ?? h.hotCore,
                          afterglow: try l.decodeIfPresent(Double.self, forKey: .afterglow) ?? h.afterglow,
                          scanlines: try l.decodeIfPresent(Float.self, forKey: .scanlines) ?? h.scanlines,
                          glass: try l.decodeIfPresent(Float.self, forKey: .glass) ?? h.glass)
        }
        theme = t.sanitized
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        let t = theme
        try c.encode(t.name, forKey: .name)
        for (key, color) in [(Keys.lit, t.lit), (.peak, t.peak), (.ghost, t.ghost), (.background, t.background), (.trail, t.trail)] {
            try c.encode(color.hex, forKey: key)
        }
        try c.encodeIfPresent(t.litTop?.hex, forKey: .litTop)
        try c.encode(t.glow, forKey: .glow)
        try c.encode(t.accents.map(\.hex), forKey: .accents)
        try c.encode(t.meter.map(\.hex), forKey: .meter)
        var l = c.nestedContainer(keyedBy: LookKeys.self, forKey: .look)
        try l.encode(t.look.bloom, forKey: .bloom)
        try l.encode(t.look.bloomRadius, forKey: .bloomRadius)
        try l.encode(t.look.cornerRadius, forKey: .cornerRadius)
        try l.encode(t.look.hotCore, forKey: .hotCore)
        try l.encode(t.look.afterglow, forKey: .afterglow)
        try l.encode(t.look.scanlines, forKey: .scanlines)
        try l.encode(t.look.glass, forKey: .glass)
    }
}

private extension KeyedDecodingContainer {
    /// A color as `"#RRGGBB"`, `"#RRGGBBAA"` or `{"r", "g", "b", "a"}`.
    func color(_ key: Key) throws -> RGBA? {
        guard contains(key) else { return nil }
        if let hex = try? decode(String.self, forKey: key) { return RGBA(hex: hex) }
        return try decode(RGBA.self, forKey: key)
    }

    func colors(_ key: Key) throws -> [RGBA]? {
        guard contains(key) else { return nil }
        if let hexes = try? decode([String].self, forKey: key) { return hexes.compactMap(RGBA.init(hex:)) }
        return try decode([RGBA].self, forKey: key)
    }
}

extension RGBA {
    /// `"#RRGGBB"` or `"#RRGGBBAA"`, with or without the `#`.
    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt32(s, radix: 16) else { return nil }
        let full = s.count == 6 ? v << 8 | 0xFF : v
        func byte(_ shift: UInt32) -> Float { Float((full >> shift) & 0xFF) / 255 }
        self.init(byte(24), byte(16), byte(8), byte(0))
    }

    /// `"#RRGGBB"`, with the alpha only when it isn't 1.
    public var hex: String {
        func byte(_ v: Float) -> String { String(format: "%02X", Int((min(1, max(0, v)) * 255).rounded())) }
        return "#" + byte(r) + byte(g) + byte(b) + (a < 1 ? byte(a) : "")
    }

    var clamped: RGBA { RGBA(Self.unit(r), Self.unit(g), Self.unit(b), Self.unit(a)) }

    private static func unit(_ v: Float) -> Float { v.isFinite ? min(1, max(0, v)) : 0 }
}

/// Pulls a value into range. Not-a-number becomes the bottom of the range.
private func fit<T: BinaryFloatingPoint>(_ v: T, _ range: ClosedRange<T>) -> T {
    v.isNaN ? range.lowerBound : min(range.upperBound, max(range.lowerBound, v))
}

/// The longest name kept, in characters.
private let nameLength = 40

private func cleanName(_ name: String, fallback: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : String(trimmed.prefix(nameLength))
}

extension Theme {
    /// Within the ranges the presets use, with room to spare, so an imported theme can't hide the bars or
    /// make the glow pass slow. Accents and meter colors are filled out to the counts the renderers expect.
    var sanitized: Theme {
        var t = self
        t.name = cleanName(name, fallback: "Imported Theme")
        (t.lit, t.peak, t.background, t.trail) = (lit.clamped, peak.clamped, background.clamped, trail.clamped)
        t.litTop = litTop?.clamped
        t.ghost = ghost.clamped
        // Renderers treat a segment at 0.3 alpha or more as lit.
        t.ghost.a = min(t.ghost.a, 0.25)
        t.glow = fit(glow, 0...1.5)
        t.accents = (accents.map(\.clamped) + [t.peak, t.peak]).prefix(2).map { $0 }
        t.meter = (meter.map(\.clamped) + Theme.defaultMeter.dropFirst(min(3, meter.count))).prefix(3).map { $0 }
        t.look.bloom = fit(look.bloom, 0...2)
        t.look.bloomRadius = fit(look.bloomRadius, 0...32)
        t.look.cornerRadius = fit(look.cornerRadius, 0...1)
        t.look.hotCore = fit(look.hotCore, 0...1)
        t.look.afterglow = fit(look.afterglow, 0...1)
        t.look.scanlines = fit(look.scanlines, 0...1)
        t.look.glass = fit(look.glass, 0...1)
        return t
    }
}

extension NamedStyle {
    /// Within ranges the analyzer and renderers handle well. Bands and rows are capped so a big deck, which
    /// doubles both (`GridDensity`), stays cheap to draw.
    var sanitized: NamedStyle {
        var s = style
        s.bands = min(96, max(4, s.bands))
        s.rows = min(48, max(4, s.rows))
        s.tilt = fit(s.tilt, 0...0.9)
        s.maxHz = fit(s.maxHz, 200...20_000)
        s.minHz = fit(s.minHz, 20...(s.maxHz / 4))
        s.floorDB = fit(s.floorDB, -120 ... -20)
        s.attackTime = fit(s.attackTime, 0.001...1)
        s.decayPerSecond = fit(s.decayPerSecond, 0.1...20)
        s.peakHold = fit(s.peakHold, 0...5)
        s.peakFallPerSecond = fit(s.peakFallPerSecond, 0.05...10)
        s.gapX = fit(s.gapX, 0...0.8)
        s.gapY = fit(s.gapY, 0...0.8)
        s.cutPeakHold = fit(s.cutPeakHold, 0...5)
        s.cutDecayPerSecond = fit(s.cutDecayPerSecond, 0.1...20)
        s.trailStep = s.trailStep <= 0 ? 0 : fit(s.trailStep, 0.01...1)
        s.slopeDB = fit(s.slopeDB, -6...9)
        s.autoGainDB = fit(s.autoGainDB, 0...40)
        // At least a few updates a second, so a deck can't look frozen.
        s.tick = s.tick <= 0 ? 0 : fit(s.tick, 1.0 / 120 ... 0.25)
        s.riseRate = s.riseRate <= 0 ? 0 : fit(s.riseRate, 0.5...100)
        return NamedStyle(name: cleanName(name, fallback: "Imported Style"), style: s)
    }
}

extension ScenePicture {
    /// The picture is at most 16 rows of 64. `#` lights a segment and anything else is dark. Rows are padded to
    /// the same length. Nil when nothing would light.
    var sanitized: ScenePicture? {
        let lines = rows.prefix(16).map { String($0.prefix(64)).map { $0 == "#" ? "#" : "." }.joined() }
        let width = lines.map(\.count).max() ?? 0
        guard width > 0, lines.contains(where: { $0.contains("#") }) else { return nil }
        let padded = lines.map { $0 + String(repeating: ".", count: width - $0.count) }
        return ScenePicture(name: cleanName(name, fallback: "Imported Picture"), rows: padded)
    }
}

// MARK: Importing into a deck

/// What an import added, for the message the platform shows afterwards.
public struct ImportResult: Hashable, Sendable {
    public var themes: [String] = []
    public var styles: [String] = []
    public var scenes: [String] = []

    public init() {}

    /// One or two sentences, such as "Imported 2 themes and 1 scene picture. Now showing Neon."
    public var message: String {
        func count(_ n: Int, _ one: String, _ many: String) -> String? { n == 0 ? nil : "\(n) \(n == 1 ? one : many)" }
        let parts = [count(themes.count, "theme", "themes"), count(styles.count, "display style", "display styles"),
                     count(scenes.count, "scene picture", "scene pictures")].compactMap { $0 }
        let list = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts.first ?? "nothing"
        var text = "Imported \(list)."
        if let first = themes.first { text += " Now showing \(first)." }
        if !scenes.isEmpty { text += " Scene pictures play now and then, and from Play Now." }
        return text
    }
}

extension DeckConfig {
    /// Adds a file's themes, styles and scene pictures, and switches to its first theme and style.
    /// Importing something with the name of one already imported replaces it, so a fixed file can be imported
    /// again. A name that a built-in one uses gets " (Imported)" added, so the presets stay as designed.
    @discardableResult
    public mutating func importing(_ file: FaceplateFile) -> ImportResult {
        var result = ImportResult()
        for var theme in file.themes {
            theme.name = Self.unique(theme.name, avoiding: Theme.presets.map(\.name))
            Self.upsert(theme, into: &importedThemes, name: \.name)
            result.themes.append(theme.name)
        }
        for var style in file.styles {
            style.name = Self.unique(style.name, avoiding: SpectrumStyle.presets.map(\.name))
            Self.upsert(style, into: &importedStyles, name: \.name)
            result.styles.append(style.name)
        }
        for var picture in file.scenes {
            picture.name = Self.unique(picture.name, avoiding: ScenePicture.builtInNames)
            Self.upsert(picture, into: &effects.pictures, name: \.name)
            effects.picturesOff.remove(picture.name)
            result.scenes.append(picture.name)
        }
        if let name = result.themes.first, let theme = importedThemes.first(where: { $0.name == name }) { self.theme = theme }
        if let name = result.styles.first, let style = importedStyles.first(where: { $0.name == name }) {
            spectrumStyle = style.style
        }
        return result
    }

    /// Takes an imported theme away. A deck showing it goes back to the first preset.
    public mutating func removeTheme(named name: String) {
        importedThemes.removeAll { $0.name == name }
        lookAdjustments[name] = nil
        if theme.name == name, !Theme.presets.contains(where: { $0.name == name }) { theme = Theme.presets[0] }
    }

    /// Takes an imported style away. A deck showing it goes back to the first preset.
    public mutating func removeStyle(named name: String) {
        guard let index = importedStyles.firstIndex(where: { $0.name == name }) else { return }
        let removed = importedStyles.remove(at: index)
        if spectrumStyle == removed.style, !styles.contains(where: { $0.style == removed.style }) {
            spectrumStyle = SpectrumStyle.presets[0].style
        }
    }

    public mutating func removePicture(named name: String) {
        effects.pictures.removeAll { $0.name == name }
        effects.picturesOff.remove(name)
    }

    /// The current style's name: a preset's, an imported one's, or nil for one that is neither.
    public var styleName: String? { styles.first { $0.style == spectrumStyle }?.name }

    /// What Export saves: the theme as it looks now, with the user's glow tweaks in it, and the display style
    /// when it isn't a preset.
    public var exportFile: FaceplateFile {
        let custom = SpectrumStyle.presets.contains { $0.style == spectrumStyle } ? nil
            : NamedStyle(name: styleName ?? "\(theme.name) Style", style: spectrumStyle)
        return FaceplateFile(themes: [displayTheme], styles: custom.map { [$0] } ?? [])
    }

    /// A file name for `exportFile`, such as "Head Unit.faceplate.json". Characters no OS allows in a name are dropped.
    public var exportFileName: String {
        let safe = theme.name.filter { !"/\\:*?\"<>|".contains($0) }.trimmingCharacters(in: .whitespaces)
        return (safe.isEmpty ? "Theme" : safe) + "." + FaceplateFile.fileExtension
    }

    private static func unique(_ name: String, avoiding builtIn: [String]) -> String {
        builtIn.contains(name) ? String((name + " (Imported)").prefix(nameLength + 11)) : name
    }

    private static func upsert<T>(_ value: T, into list: inout [T], name: KeyPath<T, String>) {
        if let i = list.firstIndex(where: { $0[keyPath: name] == value[keyPath: name] }) { list[i] = value } else { list.append(value) }
    }
}
