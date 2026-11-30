import AppKit
import NeonAudioMac
import NeonCore
import ServiceManagement

/// The menu bar item. The menu is rebuilt each time it opens, so the app list and check marks are always current.
@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let deck: DeckController
    private let meter: MenuBarMeter

    init(deck: DeckController) {
        self.deck = deck
        meter = MenuBarMeter(button: statusItem.button!)
        super.init()
        deck.onFrame = { [weak self] frame in self?.showMeter(frame) }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Called when the deck's settings change, because frames stop arriving when nothing needs the audio.
    func deckChanged() {
        if !deck.config.menuBarShowsBars { meter.showIcon() }
    }

    private func showMeter(_ frame: SpectrumFrame) {
        if deck.config.menuBarShowsBars { meter.show(frame, theme: deck.config.displayTheme, width: deck.config.menuBarWidth) } else { meter.showIcon() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let config = deck.config

        menu.addItem(disabled(statusText))
        menu.addItem(ActionItem(config.deckHidden ? "Show Deck" : "Hide Deck") { [deck] in deck.update { $0.deckHidden.toggle() } })
        menu.addItem(.separator())

        menu.addItem(disabled("Listen To"))
        menu.addItem(ActionItem("All System Audio", checked: config.source == .system) { [deck] in
            deck.update { $0.source = .system }
        })
        var listed = Set<BundleID>()
        for app in Self.audioApps() {
            listed.insert(app.id)
            let item = ActionItem(app.playing ? "\(app.name)  ♪" : app.name, checked: config.source == .app(app.id)) { [deck] in
                deck.update { $0.source = .app(app.id) }
            }
            item.image = app.icon
            menu.addItem(item)
        }
        if case .app(let id) = config.source, !listed.contains(id) {
            menu.addItem(ActionItem("\(id.raw) (not running)", checked: true) {})
        }
        menu.addItem(.separator())

        let themes = NSMenu()
        for theme in Theme.presets {
            themes.addItem(ActionItem(theme.name, checked: config.theme == theme) { [deck] in deck.update { $0.theme = theme } })
        }
        menu.addItem(submenu("Theme", themes))

        let opacity = NSMenu()
        for value in [1.0, 0.85, 0.7, 0.5] {
            opacity.addItem(ActionItem("\(Int(value * 100))%", checked: config.opacity == value) { [deck] in
                deck.update { $0.opacity = value }
            })
        }
        menu.addItem(submenu("Opacity", opacity))

        let orientation = NSMenu()
        let orientationNames: [Orientation: String] = [.up: "Bars Grow Up", .right: "Bars Grow Right", .down: "Bars Grow Down", .left: "Bars Grow Left"]
        for value in Orientation.allCases {
            orientation.addItem(ActionItem(orientationNames[value]!, checked: config.orientation == value) { [deck] in
                deck.update { $0.orientation = value }
            })
        }
        menu.addItem(submenu("Orientation", orientation))

        let size = NSMenu()
        let current = deck.currentSize
        for preset in DeckSize.allCases {
            size.addItem(ActionItem(preset.displayName, checked: current == preset) { [deck] in deck.resize(to: preset) })
        }
        menu.addItem(submenu("Size", size))

        menu.addItem(submenu("Look", lookMenu(config.lookAdjustment)))
        menu.addItem(submenu("Effects", effectsMenu(config.effects)))

        let frameRate = NSMenu()
        for value in FrameRate.allCases {
            let title = value == .smooth ? "60 fps (Smooth)" : "30 fps (Battery Saver)"
            frameRate.addItem(ActionItem(title, checked: config.frameRate == value) { [deck] in deck.update { $0.frameRate = value } })
        }
        menu.addItem(submenu("Frame Rate", frameRate))

        let menuBar = NSMenu()
        let menuBarNames: [MenuBarDisplay: String] = [
            .icon: "Plain Icon", .barsWhenHidden: "Live Bars While the Deck Is Hidden", .bars: "Live Bars Always",
        ]
        for value in MenuBarDisplay.allCases {
            menuBar.addItem(ActionItem(menuBarNames[value]!, checked: config.menuBarDisplay == value) { [deck] in
                deck.update { $0.menuBarDisplay = value }
            })
        }
        menuBar.addItem(.separator())
        menuBar.addItem(disabled("Width"))
        for value in MenuBarWidth.allCases {
            menuBar.addItem(ActionItem("\(value.displayName) (\(value.columns) bars)", checked: config.menuBarWidth == value) { [deck] in
                deck.update { $0.menuBarWidth = value }
            })
        }
        menu.addItem(submenu("Menu Bar Icon", menuBar))
        menu.addItem(.separator())

        menu.addItem(ToggleItem("Show Background", on: config.showBackground) { [deck] in deck.update { $0.showBackground.toggle() } })
        menu.addItem(ToggleItem("Bass Trail", on: config.showTrail) { [deck] in deck.update { $0.showTrail.toggle() } })
        menu.addItem(ToggleItem("Side Meters", on: config.showSideMeters) { [deck] in deck.update { $0.showSideMeters.toggle() } })
        menu.addItem(ToggleItem("Frequency Labels", on: config.showsFrequencyLabels) { [deck] in
            deck.update { $0.showsFrequencyLabels.toggle() }
        })
        menu.addItem(ToggleItem("Always on Top", on: config.alwaysOnTop) { [deck] in deck.update { $0.alwaysOnTop.toggle() } })
        menu.addItem(ToggleItem("Click Through", on: config.clickThrough) { [deck] in deck.update { $0.clickThrough.toggle() } })
        menu.addItem(.separator())
        menu.addItem(ToggleItem("Open at Login", on: SMAppService.mainApp.status == .enabled) { Self.toggleOpenAtLogin() })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Quit NeonDeck") { NSApp.terminate(nil) })
    }

    /// Sliders scale the theme's own look. 100% is the theme as designed.
    private func lookMenu(_ adjustment: LookAdjustment) -> NSMenu {
        let menu = NSMenu()
        let sliders: [(String, WritableKeyPath<LookAdjustment, Double>)] = [
            ("Glow", \.glow), ("Afterglow", \.afterglow), ("Scanlines", \.scanlines),
        ]
        for (title, path) in sliders {
            menu.addItem(SliderItem(title, value: adjustment[keyPath: path]) { [deck] value in
                deck.update { $0.lookAdjustment[keyPath: path] = value }
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Reset to Theme Default") { [deck] in deck.update { $0.lookAdjustment = .none } })
        return menu
    }

    private func effectsMenu(_ settings: EffectSettings) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(disabled("Random Effects"))
        let choices: [(String, EffectFrequency?)] = [("Off", nil)] + EffectFrequency.allCases.map { ($0.displayName, $0) }
        for (title, value) in choices {
            menu.addItem(ActionItem(title, checked: settings.schedule == value) { [deck] in deck.update { $0.effects.schedule = value } })
        }
        menu.addItem(.separator())

        for (title, kinds) in [("Styles", EffectKind.sweeps), ("Scene Pictures", EffectKind.scenes)] {
            menu.addItem(disabled(title))
            for kind in kinds {
                menu.addItem(ToggleItem(kind.displayName, on: settings.kinds.contains(kind)) { [deck] in
                    deck.update { config in
                        if config.effects.kinds.contains(kind) { config.effects.kinds.remove(kind) } else { config.effects.kinds.insert(kind) }
                    }
                })
            }
            menu.addItem(.separator())
        }

        menu.addItem(ToggleItem("Power-On Animation", on: settings.powerOn) { [deck] in deck.update { $0.effects.powerOn.toggle() } })
        menu.addItem(.separator())

        let preview = NSMenu()
        for kind in EffectKind.allCases {
            preview.addItem(ActionItem(kind.displayName) { [deck] in deck.playEffect(kind) })
        }
        menu.addItem(submenu("Play Now", preview))
        return menu
    }

    /// macOS owns this setting. It also appears in System Settings > General > Login Items,
    /// so the checkbox reads the live state instead of keeping its own copy.
    private static func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nYou can also add NeonDeck in System Settings > General > Login Items."
            alert.runModal()
        }
    }

    private var statusText: String {
        if !deck.config.needsAudio { return "Deck hidden. Not listening." }
        return switch deck.feed.state {
        case .idle: "Not listening"
        case .running(.system): "Listening to all system audio"
        case .running(.app(let id)): "Listening to \(Self.name(of: id))"
        case .sourceGone(let id): "\(Self.name(of: id)) is closed. Showing all audio."
        case .failed(let reason): "Audio capture failed: \(reason)"
        }
    }

    private struct AudioApp { let id: BundleID; let name: String; let icon: NSImage?; let playing: Bool }

    /// Regular apps that have opened audio. Helper processes count toward their app, so Chrome is
    /// marked playing when its helper plays.
    private static func audioApps() -> [AudioApp] {
        let processes = ProcessList.all()
        let own = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var apps: [AudioApp] = []
        for p in processes {
            guard let raw = p.bundleID?.raw, raw != own, !seen.contains(raw),
                  let running = NSRunningApplication.runningApplications(withBundleIdentifier: raw).first,
                  running.activationPolicy == .regular else { continue }
            seen.insert(raw)
            let playing = processes.contains { q in
                guard q.isRunningOutput, let qid = q.bundleID?.raw else { return false }
                return qid == raw || qid.hasPrefix(raw + ".")
            }
            apps.append(AudioApp(id: BundleID(raw), name: running.localizedName ?? raw, icon: icon(for: running), playing: playing))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func icon(for app: NSRunningApplication) -> NSImage? {
        guard let image = app.icon?.copy() as? NSImage else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    private static func name(of id: BundleID) -> String {
        NSRunningApplication.runningApplications(withBundleIdentifier: id.raw).first?.localizedName
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id.raw)?.deletingPathExtension().lastPathComponent
            ?? id.raw
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

/// A menu item that runs a closure, so no selector plumbing is needed per item.
@MainActor
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("ActionItem is built in code") }

    @objc private func fire() { handler() }
}

/// A checkbox inside the menu. Clicking it toggles the setting and leaves the menu open,
/// so several options can be changed in one visit. Ordinary menu items always close the menu.
@MainActor
final class ToggleItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, on: Bool, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: nil, keyEquivalent: "")
        let checkbox = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        checkbox.state = on ? .on : .off
        checkbox.font = NSFont.menuFont(ofSize: 0)
        checkbox.sizeToFit()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: checkbox.frame.width + 28, height: 22))
        checkbox.setFrameOrigin(NSPoint(x: 14, y: (22 - checkbox.frame.height) / 2))
        container.addSubview(checkbox)
        view = container
        checkbox.target = self
        checkbox.action = #selector(toggled)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("ToggleItem is built in code") }

    @objc private func toggled() { handler() }
}

/// A labelled slider inside the menu, from 0% to 200%. Dragging updates the deck live and keeps the menu open.
@MainActor
final class SliderItem: NSMenuItem {
    private let handler: (Double) -> Void
    private let valueLabel = NSTextField(labelWithString: "")

    init(_ title: String, value: Double, handler: @escaping (Double) -> Void) {
        self.handler = handler
        super.init(title: title, action: nil, keyEquivalent: "")
        let width: CGFloat = 260, height: CGFloat = 26
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        let label = NSTextField(labelWithString: title)
        label.font = NSFont.menuFont(ofSize: 0)
        label.frame = NSRect(x: 14, y: 4, width: 70, height: 18)
        container.addSubview(label)

        let slider = NSSlider(value: value, minValue: 0, maxValue: 2, target: nil, action: nil)
        slider.isContinuous = true
        slider.numberOfTickMarks = 9
        slider.allowsTickMarkValuesOnly = false
        slider.frame = NSRect(x: 86, y: 2, width: 124, height: 22)
        slider.target = self
        slider.action = #selector(changed(_:))
        container.addSubview(slider)

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: 212, y: 5, width: 40, height: 16)
        container.addSubview(valueLabel)
        show(value)
        view = container
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("SliderItem is built in code") }

    @objc private func changed(_ slider: NSSlider) {
        // Snap within 3% of 100% so the theme's exact default is easy to land on.
        let value = abs(slider.doubleValue - 1) < 0.03 ? 1 : (slider.doubleValue * 20).rounded() / 20
        show(value)
        handler(value)
    }

    private func show(_ value: Double) { valueLabel.stringValue = "\(Int((value * 100).rounded()))%" }
}
