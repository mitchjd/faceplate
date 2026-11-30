import Foundation
import FaceplateCore
import FaceplateWin32

/// The tray icon's menu. It draws `SettingsLayout.trayMenu`, the everyday settings shared with the Mac, and puts
/// every settings page under Settings as a submenu, so all of `SettingsLayout.pages` is reachable in the same order.
/// Win32 menus can't hold sliders, so a slider is a submenu of steps. The menu is rebuilt each time it opens,
/// so the app list and check marks are always current.
final class TrayMenu {
    private unowned let deck: DeckController
    private var actions: [Int32: () -> Void] = [:]
    private var nextID: Int32 = 1

    init(deck: DeckController) { self.deck = deck }

    func show() {
        actions = [:]
        nextID = 1
        let root = fp_menu_create()!
        let config = deck.config
        for entry in SettingsLayout.trayMenu {
            switch entry {
            case .status:
                item(root, deck.statusText, disabled: true)
            case .showHideDeck:
                item(root, config.deckHidden ? "Show Deck" : "Hide Deck") { [deck] in deck.update { $0.deckHidden.toggle() } }
            case .setting(let id):
                if let setting = SettingsLayout.item(id, in: config) { add(setting, to: root, config: config) }
            case .platform(let setting):
                add(setting, title: nil, to: root, config: config)
            case .openSettings:
                submenu(root, "Settings") { menu in
                    for page in SettingsLayout.pages(for: config) {
                        submenu(menu, page.title) { add(page, to: $0, config: config) }
                    }
                }
            case .quit:
                item(root, "Quit Faceplate") { [deck] in deck.powerOff { fp_quit() } }
            case .separator:
                fp_menu_separator(root)
            }
        }
        let chosen = fp_menu_popup(deck.handle, root)
        actions[chosen]?()
    }

    /// A settings page: each group under its heading, with separators between groups.
    private func add(_ page: SettingsPage, to menu: UnsafeMutableRawPointer, config: DeckConfig) {
        for (index, group) in page.groups.enumerated() {
            if index > 0 { fp_menu_separator(menu) }
            if let title = group.title { item(menu, title, disabled: true) }
            for setting in group.items { add(setting, to: menu, config: config) }
        }
    }

    /// One shared setting: a checked item, a submenu of choices or steps, or an action.
    private func add(_ setting: SettingItem, to menu: UnsafeMutableRawPointer, config: DeckConfig) {
        switch setting.control {
        case .toggle(let get, let set):
            item(menu, setting.title, checked: get(config)) { [deck] in deck.update { set(&$0, !get($0)) } }
        case .choice(let options):
            submenu(menu, setting.title) { sub in
                for option in options {
                    item(sub, option.title, checked: option.isSelected(config), radio: true) { [deck] in deck.update(option.select) }
                }
            }
        case .slider(let get, let set, let range, let step):
            let value = get(config)
            submenu(menu, "\(setting.title)  \(percent(value))") { sub in
                for v in SettingControl.menuSteps(range: range, step: step) {
                    item(sub, percent(v), checked: abs(v - value) < step / 2, radio: true) { [deck] in deck.update { set(&$0, v) } }
                }
            }
        case .button(let action):
            item(menu, setting.title) { [deck] in deck.update(action) }
        case .platform(let platform):
            add(platform, title: setting.title, to: menu, config: config)
        }
    }

    private func add(_ setting: PlatformSetting, title: String?, to menu: UnsafeMutableRawPointer, config: DeckConfig) {
        switch setting {
        case .audioSource:
            item(menu, title ?? "Listen To", disabled: true)
            item(menu, "All System Audio", checked: config.source == .system, radio: true) { [deck] in
                deck.update { $0.source = .system }
            }
            var listed = Set<BundleID>()
            for app in AudioApp.running() {
                listed.insert(app.id)
                item(menu, app.playing ? "\(app.name)  ♪" : app.name, checked: config.source == .app(app.id), radio: true) { [deck] in
                    deck.update { $0.source = .app(app.id) }
                }
            }
            if case .app(let id) = config.source, !listed.contains(id) {
                item(menu, "\(AudioApp.name(of: id)) (not running)", checked: true, radio: true)
            }
        case .windowSize:
            let current = deck.currentSize
            submenu(menu, title ?? "Size") { sub in
                for preset in DeckSize.allCases {
                    item(sub, preset.displayName, checked: current == preset, radio: true) { [deck] in deck.resize(to: preset) }
                }
            }
        case .openAtLogin:
            item(menu, title ?? "Open at Login", checked: fp_login_item_enabled() != 0) {
                if fp_login_item_set(fp_login_item_enabled() != 0 ? 0 : 1) == 0 {
                    fp_alert("Couldn't change Open at Login",
                             "You can also add Faceplate in Settings > Apps > Startup.")
                }
            }
        case .playEffect:
            submenu(menu, title ?? "Play Now") { sub in
                for effect in config.effects.playable {
                    item(sub, effect.displayName) { [deck] in deck.playEffect(effect) }
                }
            }
        case .library:
            item(menu, "Import Themes…") { [deck] in SharedFiles.importFile(into: deck) }
            item(menu, "Export Current Theme…") { [deck] in SharedFiles.export(from: deck) }
        }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private func item(_ menu: UnsafeMutableRawPointer, _ title: String, checked: Bool = false, radio: Bool = false,
                      disabled: Bool = false, action: (() -> Void)? = nil) {
        let id = nextID
        nextID += 1
        if let action { actions[id] = action }
        var flags: Int32 = 0
        if checked { flags |= Int32(FP_CHECKED) }
        if radio { flags |= Int32(FP_RADIO) }
        if disabled || action == nil { flags |= Int32(FP_DISABLED) }
        // An ampersand marks a keyboard shortcut in Win32 menus. Doubled, it shows as itself.
        fp_menu_item(menu, id, title.replacingOccurrences(of: "&", with: "&&"), flags)
    }

    private func submenu(_ menu: UnsafeMutableRawPointer, _ title: String, build: (UnsafeMutableRawPointer) -> Void) {
        let sub = fp_menu_create()!
        build(sub)
        fp_menu_submenu(menu, title.replacingOccurrences(of: "&", with: "&&"), sub)
    }
}
