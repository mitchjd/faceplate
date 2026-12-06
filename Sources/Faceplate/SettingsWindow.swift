import AppKit
import FaceplateCore
import SwiftUI

/// The settings window. It draws `SettingsLayout.pages` from FaceplateCore, so the Windows app can show the same
/// settings with its own controls. Each control reads `DeckConfig` and writes it through `DeckController.update`.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let model: SettingsModel
    private var window: NSWindow?

    init(deck: DeckController, updater: Updater) {
        model = SettingsModel(deck: deck, updater: updater)
    }

    /// Opens the window, on `page` if given.
    func show(page: SettingsPage.ID? = nil) {
        if let page { model.page = page }
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Faceplate Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        model.refresh()
        // Faceplate has no Dock icon, so it has to bring itself forward for the window to take focus.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// The running-app list and Open at Login can change while the window is in the background.
    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }
}

/// What the settings window shows. The deck's config is copied in on every change, including changes made
/// from the menu bar, so both stay in step.
@MainActor
final class SettingsModel: ObservableObject {
    @Published private(set) var config: DeckConfig
    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var openAtLogin = LoginItem.isEnabled
    @Published var page = SettingsPage.ID.general
    @Published private(set) var adjustingSize = false
    @Published private(set) var updates: UpdateFlow
    let deck: DeckController
    let updater: Updater

    init(deck: DeckController, updater: Updater) {
        self.deck = deck
        self.updater = updater
        config = deck.config
        updates = updater.flow
    }

    func updatesChanged() { updates = updater.flow }

    func update(_ change: (inout DeckConfig) -> Void) { deck.update(change) }
    func deckChanged() {
        config = deck.config
        adjustingSize = deck.isAdjustingSize
    }

    func refresh() {
        apps = AudioApp.running()
        openAtLogin = LoginItem.isEnabled
        config = deck.config
    }

    func toggleOpenAtLogin() {
        LoginItem.toggle()
        openAtLogin = LoginItem.isEnabled
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TabView(selection: $model.page) {
            ForEach(SettingsLayout.pages(for: model.config)) { page in
                PageView(page: page, model: model)
                    .tabItem { Label(page.title, systemImage: Self.symbol(page.id)) }
                    .tag(page.id)
            }
        }
        .frame(width: 540, height: 560)
    }

    static func symbol(_ page: SettingsPage.ID) -> String {
        switch page {
        case .general: "gearshape"
        case .display: "rectangle.3.group"
        case .look: "sparkles"
        case .effects: "wand.and.stars"
        case .menuBar: "menubar.rectangle"
        }
    }
}

private struct PageView: View {
    let page: SettingsPage
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            ForEach(page.groups.indices, id: \.self) { g in
                let group = page.groups[g]
                Section {
                    ForEach(group.items.indices, id: \.self) { i in
                        SettingRow(item: group.items[i], model: model)
                    }
                } header: {
                    if let title = group.title { Text(title) }
                } footer: {
                    if let footer = group.footer { Text(footer).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// One shared setting as a SwiftUI control.
private struct SettingRow: View {
    let item: SettingItem
    @ObservedObject var model: SettingsModel

    var body: some View {
        switch item.control {
        case .toggle(let get, let set):
            Toggle(isOn: Binding(get: { get(model.config) }, set: { on in model.update { set(&$0, on) } })) { label }
        case .choice(let options):
            Picker(selection: Binding(
                get: { item.control.selectedIndex(in: model.config) ?? -1 },
                set: { i in if options.indices.contains(i) { model.update(options[i].select) } }
            )) {
                ForEach(options.indices, id: \.self) { i in Text(options[i].title).tag(i) }
            } label: { label }
        case .slider(let get, let set, let range, let step):
            LabeledContent {
                HStack {
                    Slider(value: Binding(get: { get(model.config) }, set: { v in model.update { set(&$0, v) } }),
                           in: range, step: step)
                    Text("\(Int((get(model.config) * 100).rounded()))%")
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                }
                .frame(width: 260)
            } label: { label }
        case .button(let action):
            HStack {
                Spacer()
                Button(item.title) { model.update(action) }
            }
        case .platform(let setting):
            platform(setting)
        }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
            if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func platform(_ setting: PlatformSetting) -> some View {
        switch setting {
        case .audioSource:
            Picker(selection: Binding(get: { model.config.source }, set: { source in model.update { $0.source = source } })) {
                Text("All System Audio").tag(AudioSource.system)
                if !model.apps.isEmpty { Divider() }
                ForEach(model.apps) { app in
                    Text(app.playing ? "\(app.name)  ♪" : app.name).tag(AudioSource.app(app.id))
                }
                if case .app(let id) = model.config.source, !model.apps.contains(where: { $0.id == id }) {
                    Text("\(AudioApp.name(of: id)) (not running)").tag(model.config.source)
                }
            } label: { label }
        case .windowSize:
            LabeledContent {
                HStack {
                    Picker(selection: Binding(get: { model.deck.currentSize }, set: { size in if let size { model.deck.resize(to: size) } })) {
                        ForEach(DeckSize.allCases, id: \.self) { size in Text(size.displayName).tag(Optional(size)) }
                    } label: { EmptyView() }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Button(model.adjustingSize ? "Done" : "Resize…") { model.deck.setAdjustingSize(!model.adjustingSize) }
                }
            } label: { label }
        case .openAtLogin:
            Toggle(isOn: Binding(get: { model.openAtLogin }, set: { _ in model.toggleOpenAtLogin() })) { label }
        case .playEffect:
            LabeledContent {
                Menu("Choose an Effect") {
                    ForEach(model.config.effects.playable, id: \.self) { effect in
                        Button(effect.displayName) { model.deck.playEffect(effect) }
                    }
                }
                .fixedSize()
            } label: { label }
        case .library:
            LabeledContent {
                HStack {
                    Button("Import…") { SharedFiles.importFile(into: model.deck) }
                    Button("Export…") { SharedFiles.export(from: model.deck) }
                }
            } label: { label }
        case .updates:
            LabeledContent {
                if let action = model.updates.actionTitle {
                    Button(action) { model.updater.perform() }
                } else if model.updates.canUpdate {
                    ProgressView().controlSize(.small)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.updates.versionText)
                    Text(model.updates.statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
