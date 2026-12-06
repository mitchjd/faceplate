import Foundation
import FaceplateCore
import FaceplateWin32

/// The settings window. It draws `SettingsLayout.pages(for:)` from FaceplateCore, as the Mac's does, so both apps
/// show the same settings in the same order. FaceplateWin32 makes the Win32 controls; each row here reads
/// `DeckConfig` and writes it through `DeckController.update`.
final class SettingsWindow {
    private unowned let deck: DeckController
    private var window: OpaquePointer?
    private var page = 0
    private var apps: [AudioApp] = []
    /// What each control number does with a new value, from the last build.
    private var actions: [Int32: (Int32) -> Void] = [:]
    /// The rows shown, without their values. While the next build has the same rows, only values change, so
    /// a slider being dragged or a list being browsed isn't rebuilt under the pointer.
    private var shownShape: [String] = []

    init(deck: DeckController) { self.deck = deck }

    /// Opens the window, on `page` if given, or brings it forward.
    func show(page id: SettingsPage.ID? = nil) {
        let pages = SettingsLayout.pages(for: deck.config)
        let index = id.flatMap { id in pages.firstIndex { $0.id == id } }
        if let window {
            fp_settings_focus(window, Int32(index ?? -1))
            return
        }
        page = index ?? page
        var callbacks = FPSettingsCallbacks()
        callbacks.context = Unmanaged.passUnretained(self).toOpaque()
        callbacks.changed = { context, control, value in SettingsWindow.from(context).changed(control, value) }
        callbacks.page = { context, page in SettingsWindow.from(context).showPage(Int(page)) }
        callbacks.activated = { context in SettingsWindow.from(context).activated() }
        callbacks.closed = { context in SettingsWindow.from(context).closed() }
        apps = AudioApp.running()
        window = fp_settings_open(callbacks, "Faceplate Settings", pages.map(\.title).joined(separator: "\n"), Int32(page))
        build(force: true)
    }

    /// Call after every change to the deck's config, wherever it came from, so the window keeps in step.
    func deckChanged() { build(force: false) }

    private static func from(_ context: UnsafeMutableRawPointer?) -> SettingsWindow {
        Unmanaged<SettingsWindow>.fromOpaque(context!).takeUnretainedValue()
    }

    private func showPage(_ index: Int) {
        page = index
        build(force: true)
    }

    /// The app list and Open at Login can change while the window is in the background.
    private func activated() {
        apps = AudioApp.running()
        build(force: false)
    }

    private func closed() {
        window = nil
        shownShape = []
        actions = [:]
    }

    private func changed(_ control: Int32, _ value: Int32) {
        let action = actions[control]
        action?(value)
        // Some rows change nothing in the config, such as Play Now, which goes back to its prompt.
        build(force: false)
    }

    // MARK: Rows

    private enum Row {
        case heading(String)
        case note(String)
        case checkbox(String, String?, Bool, (Bool) -> Void)
        case choice(String, String?, [String], Int?, (Int) -> Void)
        case slider(String, String?, steps: Int, step: Int, text: String, (Int) -> Void)
        case buttons(String, String?, [String], (Int) -> Void)

        /// The row without its value.
        var shape: String {
            switch self {
            case .heading(let t): "h:\(t)"
            case .note(let t): "n:\(t)"
            case .checkbox(let t, let d, _, _): "c:\(t):\(d ?? "")"
            case .choice(let t, let d, let options, _, _): "l:\(t):\(d ?? ""):\(options.joined(separator: "\n"))"
            case .slider(let t, let d, let steps, _, _, _): "s:\(t):\(d ?? ""):\(steps)"
            case .buttons(let t, let d, let titles, _): "b:\(t):\(d ?? ""):\(titles.joined(separator: "\n"))"
            }
        }
    }

    private func build(force: Bool) {
        guard let window else { return }
        let pages = SettingsLayout.pages(for: deck.config)
        guard pages.indices.contains(page) else { return }
        let rows = rows(for: pages[page], config: deck.config)
        let shape = rows.map(\.shape)
        let rebuild = force || shape != shownShape
        if rebuild { fp_settings_begin(window) }
        actions = [:]
        for (index, row) in rows.enumerated() {
            let id = Int32(index + 1)
            switch row {
            case .heading(let text):
                if rebuild { fp_settings_heading(window, text) }
            case .note(let text):
                if rebuild { fp_settings_note(window, text) }
            case .checkbox(let title, let detail, let on, let action):
                actions[id] = { action($0 != 0) }
                if rebuild { fp_settings_checkbox(window, id, title, detail ?? "", on ? 1 : 0) } else { fp_settings_set(window, id, on ? 1 : 0, nil) }
            case .choice(let title, let detail, let options, let selected, let action):
                actions[id] = { if options.indices.contains(Int($0)) { action(Int($0)) } }
                let index = Int32(selected ?? -1)
                if rebuild {
                    fp_settings_choice(window, id, title, detail ?? "", options.joined(separator: "\n"), index)
                } else {
                    fp_settings_set(window, id, index, nil)
                }
            case .slider(let title, let detail, let steps, let step, let text, let action):
                actions[id] = { action(Int($0)) }
                if rebuild { fp_settings_slider(window, id, title, detail ?? "", Int32(steps), Int32(step), text) } else { fp_settings_set(window, id, Int32(step), text) }
            case .buttons(let title, let detail, let titles, let action):
                actions[id] = { action(Int($0)) }
                if rebuild { fp_settings_buttons(window, id, title, detail ?? "", titles.joined(separator: "\n")) }
            }
        }
        if rebuild {
            fp_settings_end(window)
            shownShape = shape
        }
    }

    /// A page's groups: each heading, its settings, and the note under them.
    private func rows(for page: SettingsPage, config: DeckConfig) -> [Row] {
        var rows: [Row] = []
        for group in page.groups {
            if let title = group.title { rows.append(.heading(title)) }
            rows += group.items.map { row(for: $0, config: config) }
            if let footer = group.footer { rows.append(.note(footer)) }
        }
        return rows
    }

    private func row(for item: SettingItem, config: DeckConfig) -> Row {
        switch item.control {
        case .toggle(let get, let set):
            return .checkbox(item.title, item.detail, get(config)) { [deck] on in deck.update { set(&$0, on) } }
        case .choice(let options):
            return .choice(item.title, item.detail, options.map(\.title), item.control.selectedIndex(in: config)) { [deck] i in
                deck.update(options[i].select)
            }
        case .slider(let get, let set, let range, let step):
            let steps = Int(((range.upperBound - range.lowerBound) / step).rounded())
            let value = get(config)
            return .slider(item.title, item.detail, steps: steps, step: Int(((value - range.lowerBound) / step).rounded()),
                           text: "\(Int((value * 100).rounded()))%") { [deck] i in
                deck.update { set(&$0, range.lowerBound + Double(i) * step) }
            }
        case .button(let action):
            return .buttons("", item.detail, [item.title]) { [deck] _ in deck.update(action) }
        case .platform(let setting):
            return row(for: setting, item: item, config: config)
        }
    }

    private func row(for setting: PlatformSetting, item: SettingItem, config: DeckConfig) -> Row {
        switch setting {
        case .audioSource:
            var sources: [AudioSource] = [.system] + apps.map { .app($0.id) }
            var names = ["All System Audio"] + apps.map { $0.playing ? "\($0.name)  ♪" : $0.name }
            if case .app(let id) = config.source, !apps.contains(where: { $0.id == id }) {
                sources.append(config.source)
                names.append("\(AudioApp.name(of: id)) (not running)")
            }
            return .choice(item.title, item.detail, names, sources.firstIndex(of: config.source)) { [deck] i in
                deck.update { $0.source = sources[i] }
            }
        case .windowSize:
            let sizes = DeckSize.allCases
            // The Mac's detail mentions its Resize… mode. Here the deck's edges can always be dragged.
            return .choice(item.title, "Bigger sizes show more, finer segments. Drag the deck's edges for any size in between.",
                           sizes.map(\.displayName), deck.currentSize.flatMap { sizes.firstIndex(of: $0) }) { [deck] i in
                deck.resize(to: sizes[i])
            }
        case .openAtLogin:
            return .checkbox(item.title, item.detail, fp_login_item_enabled() != 0) { on in
                if fp_login_item_set(on ? 1 : 0) == 0 {
                    fp_alert("Couldn't change Open at Login", "You can also add Faceplate in Settings > Apps > Startup.")
                }
            }
        case .playEffect:
            // A prompt first, so picking any effect plays it, and the list goes back to the prompt afterwards.
            let effects = config.effects.playable
            return .choice(item.title, item.detail, ["Choose an Effect…"] + effects.map(\.displayName), 0) { [deck] i in
                if i > 0 { deck.playEffect(effects[i - 1]) }
            }
        case .library:
            return .buttons(item.title, item.detail, ["Import…", "Export…"]) { [deck] i in
                if i == 0 { SharedFiles.importFile(into: deck) } else { SharedFiles.export(from: deck) }
            }
        case .updates:
            // While a check or download runs there's nothing to press, so the row is just its status.
            let flow = deck.updater.flow
            guard let action = flow.actionTitle else { return .note("\(flow.versionText). \(flow.statusText)") }
            return .buttons(flow.versionText, flow.statusText, [action]) { [deck] _ in deck.updater.perform() }
        }
    }
}
