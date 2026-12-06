import AppKit
import FaceplateCore

/// The menu bar item. It draws `SettingsLayout.trayMenu`, the everyday settings shared with every platform,
/// and opens the settings window for the rest. The menu is rebuilt each time it opens, so the app list and
/// check marks are always current.
@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let deck: DeckController
    private let updater: Updater
    private let meter: MenuBarMeter
    private let openSettings: () -> Void

    init(deck: DeckController, updater: Updater, openSettings: @escaping () -> Void) {
        self.deck = deck
        self.updater = updater
        self.openSettings = openSettings
        meter = MenuBarMeter(button: statusItem.button!)
        super.init()
        deck.onFrame = { [weak self] frame in self?.showMeter(frame) }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Opens the menu near the top right of the screen, for screenshots. The menu bar item's own window
    /// belongs to Control Centre on recent macOS, so its position isn't available here.
    func open() {
        guard let menu = statusItem.menu, let screen = NSScreen.main?.visibleFrame else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: screen.maxX - 420, y: screen.maxY - 60), in: nil)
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
        for entry in SettingsLayout.trayMenu {
            switch entry {
            case .status:
                menu.addItem(disabled(deck.statusText))
            case .update:
                if let (title, enabled) = updater.flow.trayTitle {
                    menu.addItem(enabled ? ActionItem(title) { [updater] in updater.perform() } : disabled(title))
                }
            case .showHideDeck:
                menu.addItem(ActionItem(config.deckHidden ? "Show Deck" : "Hide Deck") { [deck] in deck.update { $0.deckHidden.toggle() } })
            case .setting(let id):
                if let item = SettingsLayout.item(id, in: config) { add(item, to: menu, config: config) }
            case .platform(let setting):
                add(setting, title: nil, to: menu, config: config)
            case .openSettings:
                menu.addItem(ActionItem("Settings…", key: ",") { [openSettings] in openSettings() })
            case .quit:
                menu.addItem(ActionItem("Quit Faceplate", key: "q") { NSApp.terminate(nil) })
            case .separator:
                menu.addItem(.separator())
            }
        }
    }

    /// One shared setting as menu items: a checkbox, a submenu of choices, a slider, or an action.
    private func add(_ item: SettingItem, to menu: NSMenu, config: DeckConfig) {
        switch item.control {
        case .toggle(let get, let set):
            menu.addItem(ToggleItem(item.title, on: get(config)) { [deck] in deck.update { set(&$0, !get($0)) } })
        case .choice(let options):
            let sub = NSMenu()
            for option in options {
                sub.addItem(ActionItem(option.title, checked: option.isSelected(config)) { [deck] in deck.update(option.select) })
            }
            menu.addItem(submenu(item.title, sub))
        case .slider(let get, let set, let range, let step):
            menu.addItem(SliderItem(item.title, value: get(config), range: range, step: step) { [deck] value in
                deck.update { set(&$0, value) }
            })
        case .button(let action):
            menu.addItem(ActionItem(item.title) { [deck] in deck.update(action) })
        case .platform(let setting):
            add(setting, title: item.title, to: menu, config: config)
        }
    }

    private func add(_ setting: PlatformSetting, title: String?, to menu: NSMenu, config: DeckConfig) {
        switch setting {
        case .audioSource:
            menu.addItem(disabled(title ?? "Listen To"))
            menu.addItem(ActionItem("All System Audio", checked: config.source == .system) { [deck] in
                deck.update { $0.source = .system }
            })
            var listed = Set<BundleID>()
            for app in AudioApp.running() {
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
        case .windowSize:
            let sub = NSMenu()
            let current = deck.currentSize
            for preset in DeckSize.allCases {
                sub.addItem(ActionItem(preset.displayName, checked: current == preset) { [deck] in deck.resize(to: preset) })
            }
            sub.addItem(.separator())
            sub.addItem(ActionItem("Resize…", checked: deck.isAdjustingSize) { [deck] in deck.setAdjustingSize(!deck.isAdjustingSize) })
            menu.addItem(submenu(title ?? "Size", sub))
        case .openAtLogin:
            menu.addItem(ToggleItem(title ?? "Open at Login", on: LoginItem.isEnabled) { LoginItem.toggle() })
        case .playEffect:
            let sub = NSMenu()
            for effect in config.effects.playable {
                sub.addItem(ActionItem(effect.displayName) { [deck] in deck.playEffect(effect) })
            }
            menu.addItem(submenu(title ?? "Play Now", sub))
        case .library:
            menu.addItem(ActionItem("Import Themes…") { [deck] in SharedFiles.importFile(into: deck) })
            menu.addItem(ActionItem("Export Current Theme…") { [deck] in SharedFiles.export(from: deck) })
        case .updates:
            if let action = updater.flow.actionTitle {
                menu.addItem(ActionItem(action) { [updater] in updater.perform() })
            }
        }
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

    init(_ title: String, checked: Bool = false, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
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

/// A labelled percentage slider inside the menu. Dragging updates the deck live and keeps the menu open.
@MainActor
final class SliderItem: NSMenuItem {
    private let handler: (Double) -> Void
    private let valueLabel = NSTextField(labelWithString: "")
    private let step: Double

    init(_ title: String, value: Double, range: ClosedRange<Double>, step: Double, handler: @escaping (Double) -> Void) {
        self.handler = handler
        self.step = step
        super.init(title: title, action: nil, keyEquivalent: "")
        let width: CGFloat = 260, height: CGFloat = 26
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        let label = NSTextField(labelWithString: title)
        label.font = NSFont.menuFont(ofSize: 0)
        label.frame = NSRect(x: 14, y: 4, width: 70, height: 18)
        container.addSubview(label)

        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        slider.isContinuous = true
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
        let value = (slider.doubleValue / step).rounded() * step
        show(value)
        handler(value)
    }

    private func show(_ value: Double) { valueLabel.stringValue = "\(Int((value * 100).rounded()))%" }
}
