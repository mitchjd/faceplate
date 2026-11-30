import AppKit
import FaceplateAudioMac
import FaceplateCore
import FaceplateRenderMetal

/// One floating deck: its window, its audio feed, and its display. `config` is the single source of truth,
/// and `apply()` pushes it into the window, feed, and view.
@MainActor
final class DeckController: NSObject, NSWindowDelegate {
    private(set) var config: DeckConfig
    let feed: AudioFeed
    private let view: DeckView
    private let panel: NSPanel
    /// The effect feed. It sits beside the audio feed, and the view reads both once per frame.
    private var effects: EffectScheduler
    var onChange: ((DeckConfig) -> Void)?
    /// Every spectrum frame, for the menu bar meter.
    var onFrame: ((SpectrumFrame) -> Void)?
    /// Pulls frames while the window is hidden. The view pulls them while it shows. Only one runs,
    /// because each pull consumes the audio that arrived since the last.
    private var hiddenClock: Timer?
    /// Shown while the user adjusts the deck's size. It isn't saved: the mode ends with the app.
    private var resizeOverlay: ResizeOverlay?
    var isAdjustingSize: Bool { resizeOverlay != nil }

    init(config: DeckConfig) throws {
        self.config = config
        let feed = AudioFeed(style: config.drawnSpectrumStyle)
        self.feed = feed
        view = try DeckView(layout: config.drawnLayout, theme: config.displayTheme) { _ in .silent(bands: 0) }
        panel = NSPanel(contentRect: Self.initialRect(config.frame, orientation: config.orientation),
                        styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        effects = EffectScheduler(settings: config.effects, seed: UInt64.random(in: .min ... .max))
        super.init()
        view.spectrum = { [weak self] dt in self?.nextFrame(dt: dt) ?? .silent(bands: 0) }
        // The view pulls the spectrum first, so effects see this frame's beats.
        view.effect = { [weak self] dt in self.flatMap { $0.effects.step(dt: dt, audio: $0.lastFrame) } }

        // A titled window gives native resize edges and rounded corners. Hiding the title bar keeps the look borderless.
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 240, height: 80)
        panel.contentView = view
        panel.delegate = self

        if !config.deckHidden { panel.orderFrontRegardless() }
        apply()
    }

    /// Starts audio capture and the intro animation. Call it once the window and menu bar item exist.
    func start() {
        started = true
        apply()
        effects.handle(.launched)
    }

    private var started = false

    func update(_ change: (inout DeckConfig) -> Void) {
        var next = config
        change(&next)
        guard next != config else { return }
        if next.orientation.isVertical != config.orientation.isVertical { swapWindowAxes() }
        let sourceChanged = next.source != config.source
        config = next
        if sourceChanged { effects.handle(.sourceChanged) }
        apply()
        onChange?(config)
    }

    /// Safe to call any number of times. Each setter is a no-op when the value is unchanged.
    private func apply() {
        view.theme = config.displayTheme
        view.options = config.options
        view.orientation = config.orientation
        view.preferredFramesPerSecond = config.frameRate.rawValue
        effects.settings = config.effects
        // The view draws everything, including the background panel, which follows the floor's shape.
        panel.backgroundColor = .clear
        // The window shadow traces the content's alpha, so it would outline every bar.
        panel.hasShadow = false
        fitGrid()
        if started, config.needsAudio { feed.select(config.source) } else { feed.stop() }
        applyVisibility()
        panel.alphaValue = config.opacity
        panel.level = config.alwaysOnTop ? .floating : .normal
        panel.ignoresMouseEvents = config.clickThrough && !isAdjustingSize
    }

    /// The grid follows the window's size as it is now, so it steps finer or coarser during a drag too.
    private func fitGrid() {
        var fitted = config
        fitted.frame = WindowFrame(panel.frame)
        view.layout = fitted.drawnLayout
        feed.setStyle(fitted.drawnSpectrumStyle)
        let style = fitted.drawnSpectrumStyle
        resizeOverlay?.show(width: panel.frame.width, height: panel.frame.height, bands: style.bands, rows: style.rows)
    }

    /// Outlines the deck and takes clicks, even when it's click-through, so its edges can be dragged.
    /// Done on the overlay, or calling this with false, ends it.
    func setAdjustingSize(_ on: Bool) {
        guard on != isAdjustingSize else { return }
        if on {
            let overlay = ResizeOverlay { [weak self] in self?.setAdjustingSize(false) }
            overlay.frame = view.bounds
            view.addSubview(overlay)
            resizeOverlay = overlay
            if config.deckHidden { update { $0.deckHidden = false } }
        } else {
            resizeOverlay?.removeFromSuperview()
            resizeOverlay = nil
        }
        apply()
        onChange?(config)
    }

    private func applyVisibility() {
        if config.deckHidden == panel.isVisible {
            if config.deckHidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        }
        view.isPaused = config.deckHidden
        let wantsClock = config.deckHidden && config.needsAudio
        if wantsClock, hiddenClock == nil {
            var last = CACurrentMediaTime()
            hiddenClock = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    let now = CACurrentMediaTime()
                    _ = self?.nextFrame(dt: min(0.1, now - last))
                    last = now
                }
            }
        } else if !wantsClock {
            hiddenClock?.invalidate()
            hiddenClock = nil
        }
    }

    private var lastFrame: SpectrumFrame?

    private func nextFrame(dt: Double) -> SpectrumFrame {
        let frame = feed.frame(dt: dt)
        lastFrame = frame
        onFrame?(frame)
        return frame
    }

    func playEffect(_ effect: PlayableEffect) { effects.start(effect) }

    /// A player started a track. Its title scrolls across if it's from what the deck listens to.
    func trackChanged(_ track: NowPlaying) {
        if track.matches(config.source) { effects.handle(.trackChanged(track.title)) }
    }

    /// Plays the power-off animation, then calls `done`. Calls it at once when there's nothing to show.
    func powerOff(then done: @escaping @MainActor () -> Void) {
        let wait = config.deckHidden ? 0 : effects.powerOff()
        guard wait > 0 else { return done() }
        // A little longer, so the last segments' afterglow fades out too.
        Timer.scheduledTimer(withTimeInterval: wait + 0.2, repeats: false) { _ in MainActor.assumeIsolated { done() } }
    }

    /// The preset the window matches right now, if any. The user can still drag to any size in between.
    var currentSize: DeckSize? {
        DeckSize.matching(width: panel.frame.width, height: panel.frame.height, orientation: config.orientation)
    }

    /// Resizes around the window's center and keeps it on screen. windowDidEndLiveResize doesn't fire
    /// for programmatic changes, so the frame is saved here.
    func resize(to preset: DeckSize) {
        let (w, h) = preset.dimensions(for: config.orientation)
        setFrameOnScreen(WindowFrame(panel.frame).resized(width: w, height: h))
        saveFrame()
    }

    private func setFrameOnScreen(_ frame: WindowFrame) {
        let visible = panel.screen.map { WindowFrame($0.visibleFrame) } ?? frame
        panel.setFrame(NSRect(frame.fitted(in: visible)), display: true, animate: true)
    }

    private static func initialRect(_ saved: WindowFrame?, orientation: Orientation) -> NSRect {
        if let saved { return NSRect(saved) }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(WindowFrame.initial(orientation: orientation, visible: WindowFrame(screen), yUp: true))
    }

    /// Turning between horizontal and vertical swaps width and height around the window's center,
    /// so a 600×200 strip becomes a 200×600 column. The new frame is saved by windowDidMove.
    private func swapWindowAxes() {
        setFrameOnScreen(WindowFrame(panel.frame).axesSwapped)
    }

    private func saveFrame() {
        update { $0.frame = WindowFrame(panel.frame) }
    }

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidResize(_ notification: Notification) { fitGrid() }
    func windowDidEndLiveResize(_ notification: Notification) { saveFrame() }
}

extension WindowFrame {
    init(_ r: NSRect) { self.init(x: r.minX, y: r.minY, width: r.width, height: r.height) }
}

extension NSRect {
    init(_ f: WindowFrame) { self.init(x: f.x, y: f.y, width: f.width, height: f.height) }
}
