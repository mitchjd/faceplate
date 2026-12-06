import Foundation

/// What the settings window and the menu bar menu show, as data. Every platform draws these same pages and
/// the same menu with its own controls, so the Mac and Windows apps offer the same settings in the same order.
/// Controls read and write `DeckConfig` only. Things only the OS can provide, such as the list of running apps,
/// are `PlatformSetting`s that each platform fills in. Some pages list what the user imported, so the pages
/// depend on the config: draw them again when it changes.
public enum SettingsLayout {
    public static func pages(for config: DeckConfig) -> [SettingsPage] {
        [general, display(config), look, effects(config), menuBar]
    }

    /// The menu bar menu: the everyday settings. Everything else is in the settings window.
    public static let trayMenu: [TrayEntry] = [
        .status, .update, .showHideDeck, .separator,
        .platform(.audioSource), .separator,
        .setting(.theme), .setting(.background), .setting(.clickThrough), .separator,
        .openSettings, .separator,
        .quit,
    ]

    /// Every setting, by id.
    public static func item(_ id: SettingID, in config: DeckConfig) -> SettingItem? {
        pages(for: config).lazy.flatMap(\.groups).flatMap(\.items).first { $0.id == id }
    }

    // MARK: Pages

    static let general = SettingsPage(id: .general, title: "General", groups: [
        SettingsGroup(title: "Audio", items: [
            SettingItem(.audioSource, "Listen To", control: .platform(.audioSource),
                        detail: "All system audio, or one app. Apps playing right now show a ♪."),
        ]),
        SettingsGroup(title: "Window", items: [
            .toggle(.alwaysOnTop, "Always on Top", \.alwaysOnTop),
            .toggle(.clickThrough, "Click Through", \.clickThrough,
                    detail: "Clicks pass through the deck to the windows underneath. Turn it off from the menu bar."),
            .slider(.opacity, "Opacity", \.opacity, range: 0.3...1, step: 0.05),
            SettingItem(.size, "Size", control: .platform(.windowSize),
                        detail: "Bigger sizes show more, finer segments. Resize… lets you drag the deck's edges to any size."),
            .choice(.orientation, "Orientation", \.orientation, Orientation.allCases.map { ($0.displayName, $0) }),
        ]),
        SettingsGroup(title: "Startup", items: [
            SettingItem(.openAtLogin, "Open at Login", control: .platform(.openAtLogin)),
        ]),
        SettingsGroup(title: "Performance", items: [
            .choice(.frameRate, "Frame Rate", \.frameRate, FrameRate.allCases.map { ($0.displayName, $0) }),
        ]),
        SettingsGroup(title: "Updates", items: [
            SettingItem(.updates, "Version", control: .platform(.updates)),
            .toggle(.checkForUpdates, "Check for Updates Automatically", \.checksForUpdates,
                    detail: "Looks for a new release on GitHub when Faceplate starts and once a day. Nothing installs until you choose to."),
        ]),
    ])

    static func display(_ config: DeckConfig) -> SettingsPage { SettingsPage(id: .display, title: "Display", groups: [
        SettingsGroup(title: "Theme", items: [
            // By name: an imported theme imported again with new colors is still the one picked.
            SettingItem(.theme, "Theme", control: .choice(config.themes.map { theme in
                SettingOption(title: theme.name, isSelected: { $0.theme.name == theme.name }, select: { $0.theme = theme })
            })),
        ] + (config.importedStyles.isEmpty ? [] : [
            SettingItem(.style, "Display Style", control: .choice(config.styles.map { named in
                SettingOption(title: named.name, isSelected: { $0.spectrumStyle == named.style },
                              select: { $0.spectrumStyle = named.style })
            }), detail: "How many bars and segments, and how they move."),
        ])),
        SettingsGroup(title: "On the Deck", items: [
            .choice(.background, "Background", \.background, DeckBackground.allCases.map { ($0.displayName, $0) },
                    detail: "Unlit Cells shows the display's unlit grid behind the bars. Panel also puts it on dark glass shaped like the floor."),
            .toggle(.gradient, "Gradient", \.gradient,
                    detail: "Lit segments fade from the theme's color at the front row to a lighter one at the top, effects included."),
            .toggle(.frequencyLabels, "Frequency Labels", \.showsFrequencyLabels),
            .toggle(.bassTrail, "Bass Trail", \.showTrail,
                    detail: "Red marks that carry the bass across the floor from left to right."),
            .toggle(.sideMeters, "Side Meters", \.showSideMeters,
                    detail: "Level ladders up both sides of the floor. The left follows the lows, the right the highs."),
        ]),
        SettingsGroup(title: "Readouts", items: [
            .choice(.clock, "Clock", \.effects.clock, ClockStyle.allCases.map { ($0.displayName, $0) },
                    detail: "Shows the time in segments while nothing plays."),
            .toggle(.trackTitles, "Track Titles", \.effects.trackTitles,
                    detail: "Scrolls each new track's title across the deck, from players that share what's playing."),
        ]),
        SettingsGroup(title: "Shared Themes", items: [
            SettingItem(.library, "Import or Export", control: .platform(.library),
                        detail: "Import themes, display styles and scene pictures from a Faceplate file, or save the current theme as one to share."),
        ] + config.importedThemes.map { theme in
            SettingItem(.removeTheme(theme.name), "Remove Theme \u{201C}\(theme.name)\u{201D}",
                        control: .button { $0.removeTheme(named: theme.name) })
        } + config.importedStyles.map { style in
            SettingItem(.removeStyle(style.name), "Remove Style \u{201C}\(style.name)\u{201D}",
                        control: .button { $0.removeStyle(named: style.name) })
        } + config.effects.pictures.map { picture in
            SettingItem(.removePicture(picture.name), "Remove Picture \u{201C}\(picture.name)\u{201D}",
                        control: .button { $0.removePicture(named: picture.name) })
        }),
    ]) }

    static let look = SettingsPage(id: .look, title: "Look", groups: [
        SettingsGroup(title: nil, footer: "Each theme keeps its own look. 100% is the theme as designed.", items: [
            .slider(.glow, "Glow", \.lookAdjustment.glow, range: 0...2, step: 0.05),
            .slider(.afterglow, "Afterglow", \.lookAdjustment.afterglow, range: 0...2, step: 0.05),
            .slider(.scanlines, "Scanlines", \.lookAdjustment.scanlines, range: 0...2, step: 0.05),
            .slider(.saturation, "Saturation", \.lookAdjustment.saturation, range: 0...2, step: 0.05),
            SettingItem(.resetLook, "Reset to Theme Default", control: .button { $0.lookAdjustment = .themeDefault(for: $0.theme) }),
        ]),
    ])

    static func effects(_ config: DeckConfig) -> SettingsPage { SettingsPage(id: .effects, title: "Effects", groups: [
        SettingsGroup(title: "Random Effects", items: [
            .choice(.effectSchedule, "How Often", \.effects.schedule,
                    [("Off", nil)] + EffectFrequency.allCases.map { ($0.displayName, $0) }),
            .toggle(.followMusic, "Follow the Music", \.effects.followsMusic,
                    detail: "Effects start on a beat, and a drop in the music can bring one in early."),
        ]),
        SettingsGroup(title: "Styles", items: EffectKind.sweeps.map(effectToggle)),
        SettingsGroup(title: "Scene Pictures", footer: "A picture appears behind the bars now and then.",
                      items: EffectKind.scenes.map(effectToggle) + config.effects.pictures.map(pictureToggle)),
        SettingsGroup(title: "Intro", footer: "One of these plays at random when Faceplate starts and when you change what it listens to.",
                      items: EffectKind.intros.map(introToggle)),
        SettingsGroup(title: "Demo Mode", items: [
            .choice(.demo, "Demo Mode", \.effects.demo, DemoDelay.allCases.map { ($0.displayName, $0) },
                    detail: "Like a head unit in a showroom: in a long silence the deck plays its effects in turn, with the clock between. It uses more power than a still deck."),
        ]),
        SettingsGroup(title: "Animations", items: [
            .toggle(.powerOff, "Power-Off Animation", \.effects.powerOff, detail: "Plays when you quit Faceplate."),
            SettingItem(.playEffect, "Play Now", control: .platform(.playEffect)),
        ]),
    ]) }

    static let menuBar = SettingsPage(id: .menuBar, title: "Menu Bar", groups: [
        SettingsGroup(title: nil, items: [
            .choice(.menuBarDisplay, "Icon", \.menuBarDisplay, MenuBarDisplay.allCases.map { ($0.displayName, $0) }),
            .choice(.menuBarWidth, "Live Bars Width", \.menuBarWidth,
                    MenuBarWidth.allCases.map { ("\($0.displayName) (\($0.columns) bars)", $0) },
                    detail: "A full menu bar hides icons that don't fit, so wider costs room."),
        ]),
    ])

    private static func introToggle(_ kind: EffectKind) -> SettingItem {
        SettingItem(.intro(kind), kind.displayName, control: .toggle(
            get: { $0.effects.intros.contains(kind) },
            set: { config, on in
                if on { config.effects.intros.insert(kind) } else { config.effects.intros.remove(kind) }
            }))
    }

    private static func pictureToggle(_ picture: ScenePicture) -> SettingItem {
        let name = picture.name
        return SettingItem(.picture(name), name, control: .toggle(
            get: { !$0.effects.picturesOff.contains(name) },
            set: { config, on in
                if on { config.effects.picturesOff.remove(name) } else { config.effects.picturesOff.insert(name) }
            }))
    }

    private static func effectToggle(_ kind: EffectKind) -> SettingItem {
        SettingItem(.effect(kind), kind.displayName, control: .toggle(
            get: { $0.effects.kinds.contains(kind) },
            set: { config, on in
                if on { config.effects.kinds.insert(kind) } else { config.effects.kinds.remove(kind) }
            }))
    }
}

/// One page of the settings window, such as General or Effects.
public struct SettingsPage: Sendable, Identifiable {
    public enum ID: String, Sendable, CaseIterable { case general, display, look, effects, menuBar }
    public let id: ID
    public let title: String
    public let groups: [SettingsGroup]
}

/// Settings shown together under one heading.
public struct SettingsGroup: Sendable {
    public let title: String?
    /// A note shown under the group.
    public let footer: String?
    public let items: [SettingItem]

    public init(title: String?, footer: String? = nil, items: [SettingItem]) {
        (self.title, self.footer, self.items) = (title, footer, items)
    }
}

public enum SettingID: Hashable, Sendable {
    case audioSource, alwaysOnTop, clickThrough, opacity, size, orientation, openAtLogin, frameRate
    case updates, checkForUpdates
    case theme, style, background, gradient, frequencyLabels, bassTrail, sideMeters, clock, trackTitles, demo
    case library, removeTheme(String), removeStyle(String), removePicture(String), picture(String)
    case glow, afterglow, scanlines, saturation, resetLook
    case effectSchedule, followMusic, effect(EffectKind), intro(EffectKind), powerOff, playEffect
    case menuBarDisplay, menuBarWidth
}

public struct SettingItem: Sendable {
    public let id: SettingID
    public let title: String
    /// A sentence explaining the setting, shown under it.
    public let detail: String?
    public let control: SettingControl

    public init(_ id: SettingID, _ title: String, control: SettingControl, detail: String? = nil) {
        (self.id, self.title, self.control, self.detail) = (id, title, control, detail)
    }

    static func toggle(_ id: SettingID, _ title: String, _ path: WritableKeyPath<DeckConfig, Bool> & Sendable,
                       detail: String? = nil) -> SettingItem {
        SettingItem(id, title, control: .toggle(get: { $0[keyPath: path] }, set: { $0[keyPath: path] = $1 }), detail: detail)
    }

    static func choice<Value: Equatable & Sendable>(
        _ id: SettingID, _ title: String, _ path: WritableKeyPath<DeckConfig, Value> & Sendable,
        _ values: [(String, Value)], detail: String? = nil
    ) -> SettingItem {
        let options = values.map { name, value in
            SettingOption(title: name, isSelected: { $0[keyPath: path] == value }, select: { $0[keyPath: path] = value })
        }
        return SettingItem(id, title, control: .choice(options), detail: detail)
    }

    /// Shown as a percentage.
    static func slider(_ id: SettingID, _ title: String, _ path: WritableKeyPath<DeckConfig, Double> & Sendable,
                       range: ClosedRange<Double>, step: Double) -> SettingItem {
        SettingItem(id, title, control: .slider(get: { $0[keyPath: path] }, set: { $0[keyPath: path] = $1 },
                                                range: range, step: step))
    }
}

public enum SettingControl: Sendable {
    case toggle(get: @Sendable (DeckConfig) -> Bool, set: @Sendable (inout DeckConfig, Bool) -> Void)
    /// Pick one. Shown as a pop-up menu or, in the menu bar menu, a submenu.
    case choice([SettingOption])
    /// A value shown as a percentage. Sliders snap to `step`.
    case slider(get: @Sendable (DeckConfig) -> Double, set: @Sendable (inout DeckConfig, Double) -> Void,
                range: ClosedRange<Double>, step: Double)
    case button(@Sendable (inout DeckConfig) -> Void)
    /// Drawn by each platform from what the OS provides.
    case platform(PlatformSetting)
}

public struct SettingOption: Sendable {
    public let title: String
    public let isSelected: @Sendable (DeckConfig) -> Bool
    public let select: @Sendable (inout DeckConfig) -> Void
}

extension SettingControl {
    /// The option the config has now, if any. An imported theme, for example, matches no preset.
    public func selectedIndex(in config: DeckConfig) -> Int? {
        guard case .choice(let options) = self else { return nil }
        return options.firstIndex { $0.isSelected(config) }
    }
}

/// Settings that need the OS: each platform draws and runs these itself.
public enum PlatformSetting: Sendable {
    /// "All system audio" plus the apps that have opened audio, which only the OS can list.
    case audioSource
    /// The `DeckSize` presets, which resize the window around its centre, and a way to drag it to any size.
    case windowSize
    /// The OS's own login items.
    case openAtLogin
    /// Buttons that play each of `EffectSettings.playable` once.
    case playEffect
    /// Import a `FaceplateFile` the user picks, and export the current theme as one. The OS supplies the file dialogs.
    case library
    /// The running version, `UpdateFlow.statusText` under it, and a button for `UpdateFlow.action`.
    /// The platform fetches and installs.
    case updates
}

/// One line of the menu bar menu.
public enum TrayEntry: Sendable, Equatable {
    /// What the deck is listening to, or why it isn't.
    case status
    /// `UpdateFlow.trayTitle`, shown only while an update is on offer or installing.
    case update
    case showHideDeck
    case setting(SettingID)
    case platform(PlatformSetting)
    case openSettings
    case quit
    case separator
}

extension Orientation {
    public var displayName: String {
        switch self {
        case .up: "Bars Grow Up"
        case .right: "Bars Grow Right"
        case .down: "Bars Grow Down"
        case .left: "Bars Grow Left"
        }
    }
}

extension FrameRate {
    public var displayName: String {
        switch self {
        case .smooth: "60 fps (Smooth)"
        case .batterySaver: "30 fps (Battery Saver)"
        }
    }
}

extension MenuBarDisplay {
    public var displayName: String {
        switch self {
        case .icon: "Plain Icon"
        case .barsWhenHidden: "Live Bars While the Deck Is Hidden"
        case .bars: "Live Bars Always"
        }
    }
}
