import AppKit
import NeonAudioMac
import NeonCore
import NeonRenderMetal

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

    init(config: DeckConfig) throws {
        self.config = config
        let feed = AudioFeed(style: config.spectrumStyle)
        self.feed = feed
        view = try DeckView(layout: config.layout, theme: config.displayTheme) { _ in .silent(bands: 0) }
        panel = NSPanel(contentRect: Self.initialRect(config.frame, orientation: config.orientation),
                        styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        effects = EffectScheduler(settings: config.effects, seed: UInt64.random(in: .min ... .max))
        super.init()
        view.spectrum = { [weak self] dt in self?.nextFrame(dt: dt) ?? .silent(bands: 0) }
        view.effect = { [weak self] dt in self?.effects.step(dt: dt) }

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

    /// Starts audio capture. Call it once the window and menu bar item exist: creating the first tap
    /// can block on the system audio permission prompt, and they should show while it waits.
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
        view.layout = config.layout
        view.options = config.options
        view.orientation = config.orientation
        view.preferredFramesPerSecond = config.frameRate.rawValue
        effects.settings = config.effects
        // The view draws everything, including the background panel, which follows the floor's shape.
        panel.backgroundColor = .clear
        // The window shadow traces the content's alpha, so it would outline every bar.
        panel.hasShadow = false
        feed.setStyle(config.spectrumStyle)
        if started, config.needsAudio { feed.select(config.source) } else { feed.stop() }
        applyVisibility()
        panel.alphaValue = config.opacity
        panel.level = config.alwaysOnTop ? .floating : .normal
        panel.ignoresMouseEvents = config.clickThrough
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

    private func nextFrame(dt: Double) -> SpectrumFrame {
        let frame = feed.frame(dt: dt)
        onFrame?(frame)
        return frame
    }

    func playEffect(_ kind: EffectKind) { effects.start(kind) }

    /// The preset the window matches right now, if any. The user can still drag to any size in between.
    var currentSize: DeckSize? {
        let f = panel.frame
        return DeckSize.allCases.first { preset in
            let (w, h) = preset.dimensions(for: config.orientation)
            return abs(f.width - w) <= 24 && abs(f.height - h) <= 24
        }
    }

    /// Resizes around the window's center and keeps it on screen. windowDidEndLiveResize doesn't fire
    /// for programmatic changes, so the frame is saved here.
    func resize(to preset: DeckSize) {
        let (w, h) = preset.dimensions(for: config.orientation)
        let f = panel.frame
        setFrameOnScreen(NSRect(x: f.midX - w / 2, y: f.midY - h / 2, width: w, height: h))
        saveFrame()
    }

    private func setFrameOnScreen(_ rect: NSRect) {
        let visible = panel.screen?.visibleFrame ?? rect
        var fitted = rect
        fitted.origin.x = min(max(fitted.minX, visible.minX), visible.maxX - fitted.width)
        fitted.origin.y = min(max(fitted.minY, visible.minY), visible.maxY - fitted.height)
        panel.setFrame(fitted, display: true, animate: true)
    }

    private static func initialRect(_ saved: WindowFrame?, orientation: Orientation) -> NSRect {
        if let f = saved { return NSRect(x: f.x, y: f.y, width: f.width, height: f.height) }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let (w, h) = DeckSize.medium.dimensions(for: orientation)
        if orientation.isVertical {
            return NSRect(x: screen.maxX - w - 20, y: screen.midY - h / 2, width: w, height: h)
        }
        return NSRect(x: screen.midX - w / 2, y: screen.minY + 80, width: w, height: h)
    }

    /// Turning between horizontal and vertical swaps width and height around the window's center,
    /// so a 600×200 strip becomes a 200×600 column. The new frame is saved by windowDidMove.
    private func swapWindowAxes() {
        let f = panel.frame
        setFrameOnScreen(NSRect(x: f.midX - f.height / 2, y: f.midY - f.width / 2, width: f.height, height: f.width))
    }

    private func saveFrame() {
        let f = panel.frame
        update { $0.frame = WindowFrame(x: f.minX, y: f.minY, width: f.width, height: f.height) }
    }

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidEndLiveResize(_ notification: Notification) { saveFrame() }
}
