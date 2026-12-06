import FaceplateCore
import FaceplateWin32

/// One floating deck on Windows: its window, its audio feed, and its display. `config` is the single source of
/// truth, and `apply()` pushes it into the window and feed. Each frame, FaceplateCore's `DeckScene` decides what shows
/// and FaceplateWin32 draws exactly those items, as FaceplateRenderMetal does on the Mac.
///
/// Everything here runs on the main thread: the C layer calls back from its message loop.
final class DeckController {
    private(set) var config: DeckConfig
    var onChange: ((DeckConfig) -> Void)?
    let feed: AudioFeed
    private var deck: OpaquePointer!
    private var effects: EffectScheduler
    private var scene = DeckScene()
    /// What the screen shows now. When the next frame's items match, nothing is drawn.
    private var shown: [DrawItem]?
    private var needsRedraw = true
    private var started = false
    private var cells: [FPCell] = []
    /// `config.drawnLayout`, worked out once per change instead of every frame.
    private var layout: [PlacedElement] = []
    private let tray = TrayMeter()
    private var framesDrawn = 0
    private var smoke: (deadline: Double, done: ([String]) -> Void)?
    private var menuAt: Double?
    private lazy var menu = TrayMenu(deck: self)
    private(set) lazy var settings = SettingsWindow(deck: self)
    private(set) lazy var updater: Updater = {
        let updater = Updater(deck: self)
        updater.onChange = { [unowned self] in settings.deckChanged() }
        return updater
    }()

    enum StartError: Error, CustomStringConvertible {
        case window(String)
        var description: String { if case .window(let reason) = self { reason } else { "" } }
    }

    init(config: DeckConfig) throws {
        self.config = config
        feed = AudioFeed(style: config.drawnSpectrumStyle)
        effects = EffectScheduler(settings: config.effects, seed: UInt64.random(in: .min ... .max))

        var callbacks = FPCallbacks()
        callbacks.context = Unmanaged.passUnretained(self).toOpaque()
        callbacks.frame = { context, dt in DeckController.from(context).tick(dt: dt) }
        callbacks.moved = { context in DeckController.from(context).saveFrame() }
        callbacks.menu = { context in DeckController.from(context).menu.show() }
        callbacks.reopen = { context in DeckController.from(context).update { $0.deckHidden = false } }

        let initial = config.frame
            ?? WindowFrame.initial(orientation: config.orientation, visible: WindowFrame(fp_primary_work_area()), yUp: false)
        var error = [CChar](repeating: 0, count: 512)
        guard let deck = fp_deck_create(FPRect(initial), callbacks, &error, Int32(error.count)) else {
            throw StartError.window(String(cString: error))
        }
        self.deck = deck
        // A saved frame can sit on a monitor that's gone.
        let fitted = WindowFrame(fp_deck_frame(deck)).fitted(in: WindowFrame(fp_deck_work_area(deck)))
        fp_deck_set_frame(deck, FPRect(fitted))
        apply()
    }

    private static func from(_ context: UnsafeMutableRawPointer?) -> DeckController {
        Unmanaged<DeckController>.fromOpaque(context!).takeUnretainedValue()
    }

    /// Starts audio capture and the power-on animation.
    func start() {
        started = true
        apply()
        effects.handle(.launched)
    }

    func update(_ change: (inout DeckConfig) -> Void) {
        var next = config
        change(&next)
        guard next != config else { return }
        let turned = next.orientation.isVertical != config.orientation.isVertical
        let sourceChanged = next.source != config.source
        config = next
        // Turning between horizontal and vertical swaps the window's width and height around its centre.
        if turned {
            setFrameOnScreen(WindowFrame(fp_deck_frame(deck)).axesSwapped)
            config.frame = WindowFrame(fp_deck_frame(deck))
        }
        if sourceChanged { effects.handle(.sourceChanged) }
        apply()
        onChange?(config)
        settings.deckChanged()
    }

    /// Safe to call any number of times.
    private func apply() {
        effects.settings = config.effects
        // The grid follows the window's size, which is saved in `config.frame` once a resize ends.
        layout = config.drawnLayout
        feed.setStyle(config.drawnSpectrumStyle)
        if started, config.needsAudio { feed.select(config.source) } else { feed.stop() }
        fp_deck_set_visible(deck, config.deckHidden ? 0 : 1)
        fp_deck_set_topmost(deck, config.alwaysOnTop ? 1 : 0)
        fp_deck_set_click_through(deck, config.clickThrough ? 1 : 0)
        // While hidden, frames only feed the tray meter, which redraws at most 20 times a second.
        let fps = !config.deckHidden ? config.frameRate.rawValue : config.needsAudio ? 20 : 4
        fp_deck_set_frame_rate(deck, Int32(fps))
        if !config.menuBarShowsBars { tray.showIcon(deck) }
        needsRedraw = true
    }

    func playEffect(_ effect: PlayableEffect) { effects.start(effect) }

    /// Plays the power-off animation, then calls `done`. Calls it at once when there's nothing to show.
    func powerOff(then done: @escaping () -> Void) {
        guard quitAt == nil else { return }
        let wait = config.deckHidden ? 0 : effects.powerOff()
        guard wait > 0 else { return done() }
        // A little longer, so the last segments' afterglow fades out too.
        quitAt = (fp_now() + wait + 0.2, done)
    }

    private var quitAt: (deadline: Double, done: () -> Void)?

    var statusText: String { feed.state.statusText(needsAudio: config.needsAudio, name: AudioApp.name(of:)) }

    // MARK: Window

    /// The preset the window matches right now, if any.
    var currentSize: DeckSize? {
        let f = fp_deck_frame(deck)
        return DeckSize.matching(width: f.width, height: f.height, orientation: config.orientation)
    }

    func resize(to preset: DeckSize) {
        let (w, h) = preset.dimensions(for: config.orientation)
        setFrameOnScreen(WindowFrame(fp_deck_frame(deck)).resized(width: w, height: h))
        saveFrame()
    }

    private func setFrameOnScreen(_ frame: WindowFrame) {
        fp_deck_set_frame(deck, FPRect(frame.fitted(in: WindowFrame(fp_deck_work_area(deck)))))
    }

    private func saveFrame() {
        let frame = WindowFrame(fp_deck_frame(deck))
        update { $0.frame = frame }
    }

    // MARK: Frames

    /// For checking a build on a machine nobody watches: after `seconds`, reports what the deck did and quits.
    func smokeTest(after seconds: Double, done: @escaping ([String]) -> Void) {
        smoke = (fp_now() + seconds, done)
    }

    /// For screenshots of the menu: opens it after `seconds`, at the mouse pointer.
    func openMenu(after seconds: Double) { menuAt = fp_now() + seconds }

    /// Asks the C layer what's playing about once a second. A new title scrolls across if it's from what the
    /// deck listens to; FaceplateCore ignores the same title again.
    private func checkNowPlaying() {
        guard fp_now() - lastNowPlaying >= 1 else { return }
        lastNowPlaying = fp_now()
        var title = [CChar](repeating: 0, count: 512), app = [CChar](repeating: 0, count: 260)
        guard fp_now_playing(&title, Int32(title.count), &app, Int32(app.count)) != 0 else { return }
        let track = NowPlaying(title: String(cString: title), player: String(cString: app))
        if track.matches(config.source) { effects.handle(.trackChanged(track.title)) }
    }

    private var lastNowPlaying = 0.0

    private func tick(dt: Double) {
        if let quitAt, fp_now() >= quitAt.deadline {
            self.quitAt = nil
            quitAt.done()
        }
        if let at = menuAt, fp_now() >= at {
            menuAt = nil
            menu.show()
        }
        if let smoke, fp_now() >= smoke.deadline {
            self.smoke = nil
            let f = fp_deck_frame(deck)
            smoke.done(["frames drawn: \(framesDrawn)", "status: \(statusText)",
                        "window: \(f.x), \(f.y), \(f.width) x \(f.height) at scale \(fp_deck_scale(deck))",
                        "audio apps: \(AudioApp.running().map(\.name))",
                        "now playing: \(fp_now_playing(nil, 0, nil, 0) != 0 ? "a track" : "nothing")",
                        "version: \(updater.flow.versionText)", "updates: \(updater.flow.statusText)"])
        }
        updater.poll()
        let dt = min(0.1, dt)
        let frame = config.needsAudio ? feed.frame(dt: dt) : .silent(bands: 0)
        if config.menuBarShowsBars { tray.show(frame, theme: config.displayTheme, width: config.menuBarWidth, on: deck) }
        guard !config.deckHidden else { return }
        checkNowPlaying()
        let theme = config.displayTheme
        scene.update(layout: layout, orientation: config.orientation, theme: theme, options: config.options,
                     frame: frame, effect: effects.step(dt: dt, audio: frame), dt: dt)
        // Settled bars in silence draw the same picture again, so skip it.
        if !needsRedraw, scene.items == shown { return }
        draw(scene.items, theme: theme)
    }

    private func draw(_ items: [DrawItem], theme: Theme) {
        guard fp_frame_begin(deck) != 0 else { return }
        let orientation = Int32(Orientation.allCases.firstIndex(of: config.orientation)!)
        for item in items {
            let r = item.viewport
            let viewport = FPViewport(x: r.x, y: r.y, width: r.width, height: r.height)
            switch item.content {
            case .cells(let lit, let tilt):
                cells.removeAll(keepingCapacity: true)
                for c in lit {
                    cells.append(FPCell(u0: c.u0, v0: c.v0, u1: c.u1, v1: c.v1,
                                        r: c.color.r, g: c.color.g, b: c.color.b, a: c.color.a))
                }
                let style = FPCellStyle(tilt: Float(tilt), glow: theme.glow, orientation: orientation,
                                        corner: theme.look.cornerRadius, hotCore: theme.look.hotCore)
                cells.withUnsafeBufferPointer { fp_frame_cells(deck, viewport, $0.baseAddress, Int32($0.count), style) }
            case .labels(let labels):
                let texts = labels.map(\.text).joined(separator: "\n")
                let positions = labels.map(\.u)
                let lit = theme.brightLit
                fp_frame_labels(deck, viewport, texts, positions, Int32(labels.count), [lit.r, lit.g, lit.b, 0.85], orientation)
            }
        }
        let bg = theme.background, look = theme.look
        var post = FPPost()
        post.background = (bg.r, bg.g, bg.b, bg.a)
        post.showBackground = config.options.background == .panel ? 1 : 0
        post.bloom = look.bloom
        post.bloomRadius = look.bloomRadius
        post.scanlines = look.scanlines
        post.glass = look.glass
        post.opacity = Float(config.opacity)
        fp_frame_end(deck, post)
        framesDrawn += 1
        shown = items
        needsRedraw = false
    }

    /// For the menu, which needs the window to show itself.
    var handle: OpaquePointer { deck }
}

/// The tray icon's live spectrum. Frames arrive up to 60 times a second; the icon redraws at most 20 times
/// a second, and only when a column changes height.
final class TrayMeter {
    private static let rows = 6
    private var shown: [MiniMeter.Column]?
    private var plain = false
    private var lastDraw = 0.0

    func showIcon(_ deck: OpaquePointer) {
        guard !plain else { return }
        plain = true
        shown = nil
        fp_tray_show_icon(deck)
    }

    func show(_ frame: SpectrumFrame, theme: Theme, width: MenuBarWidth, on deck: OpaquePointer) {
        let now = fp_now()
        guard now - lastDraw >= 1.0 / 20 else { return }
        let columns = MiniMeter.columns(frame, count: width.columns, rows: Self.rows)
        guard columns != shown else { return }
        shown = columns
        plain = false
        lastDraw = now
        let lit = columns.map { Int32($0.lit) }, peak = columns.map { Int32($0.peak ?? -1) }
        let l = theme.brightLit, p = theme.peak
        fp_tray_show_meter(deck, lit, peak, Int32(columns.count), Int32(Self.rows), [l.r, l.g, l.b, 1], [p.r, p.g, p.b, 1])
    }
}

extension WindowFrame {
    init(_ r: FPRect) { self.init(x: r.x, y: r.y, width: r.width, height: r.height) }
}

extension FPRect {
    init(_ f: WindowFrame) { self.init(x: f.x, y: f.y, width: f.width, height: f.height) }
}
