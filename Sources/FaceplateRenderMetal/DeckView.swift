import AppKit
import MetalKit
import FaceplateCore

/// One deck's display on the Mac. Each frame it asks FaceplateCore's `DeckScene` what to show, then draws those items
/// with Metal. It only reads data: `spectrum` is pulled once per frame and nothing is written back.
@MainActor
public final class DeckView: MTKView, MTKViewDelegate {
    public var layout: [PlacedElement] { didSet { if layout != oldValue { needsRedraw = true } } }
    public var theme: Theme { didSet { if theme != oldValue { applyBackground() } } }
    /// The background, bass trail and side meters switches.
    public var options = DeckOptions.plain { didSet { if options != oldValue { needsRedraw = true } } }
    public var orientation = Orientation.up { didSet { if orientation != oldValue { needsRedraw = true } } }
    /// Called once per frame with the time since the last frame, in seconds.
    public var spectrum: (Double) -> SpectrumFrame
    /// Called once per frame. Returns the effect to draw, if one is playing.
    public var effect: (Double) -> ActiveEffect? = { _ in nil }

    private let queue: MTLCommandQueue
    private let spectrumRenderer: SpectrumRenderer
    private let post: PostProcess
    private let labelRenderer: LabelRenderer
    private let inFlight = DispatchSemaphore(value: 3)
    private var lastTime: CFTimeInterval?
    private var scene = DeckScene()
    /// What the screen currently shows. When the next frame's items match, nothing is drawn or presented.
    private var shown: [DrawItem]?
    private var needsRedraw = true

    public init(layout: [PlacedElement], theme: Theme, spectrum: @escaping (Double) -> SpectrumFrame) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw RenderError.noMetalDevice
        }
        self.layout = layout
        self.theme = theme
        self.spectrum = spectrum
        self.queue = queue
        spectrumRenderer = try SpectrumRenderer(device: device, pixelFormat: PostProcess.scenePixelFormat)
        post = try PostProcess(device: device, drawablePixelFormat: .bgra8Unorm)
        labelRenderer = try LabelRenderer(device: device, pixelFormat: PostProcess.scenePixelFormat)
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 60
        delegate = self
        layer?.isOpaque = false
        applyBackground()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("DeckView is built in code") }

    public enum RenderError: Error { case noMetalDevice }

    // Dragging anywhere on the display moves the window.
    public override var mouseDownCanMoveWindow: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// PostProcess paints the panel, so a change only needs a fresh frame.
    private func applyBackground() { needsRedraw = true }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsRedraw = true }

    public func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastTime.map { min(0.1, now - $0) } ?? 1.0 / 60
        lastTime = now
        scene.update(layout: layout, orientation: orientation, theme: theme, options: options,
                     frame: spectrum(dt), effect: effect(dt), dt: dt)
        // Settled bars in silence draw the same picture again, so skip it.
        if !needsRedraw, scene.items == shown { return }

        inFlight.wait()
        let size = drawableSize
        let scenePass = MTLRenderPassDescriptor()
        let targets = post.sceneTextures(for: size)
        for (i, texture) in [targets.scene, targets.mask].enumerated() {
            scenePass.colorAttachments[i].texture = texture
            scenePass.colorAttachments[i].loadAction = .clear
            scenePass.colorAttachments[i].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            scenePass.colorAttachments[i].storeAction = .store
        }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let cmd = queue.makeCommandBuffer(), let encoder = cmd.makeRenderCommandEncoder(descriptor: scenePass) else {
            inFlight.signal()
            return
        }
        for item in scene.items {
            // Viewports have their origin at the bottom left. Metal's start at the top left.
            let r = item.viewport
            encoder.setViewport(MTLViewport(originX: r.x * size.width, originY: (1 - r.y - r.height) * size.height,
                                            width: r.width * size.width, height: r.height * size.height, znear: 0, zfar: 1))
            switch item.content {
            case .cells(let cells, let tilt):
                spectrumRenderer.encode(cells, tilt: tilt, theme: theme, orientation: orientation, into: encoder)
            case .labels(let labels):
                labelRenderer.encode(labels, theme: theme, orientation: orientation,
                                     viewportPixels: CGSize(width: r.width * size.width, height: r.height * size.height),
                                     into: encoder)
            }
        }
        encoder.endEncoding()
        post.encode(look: theme.look, theme: theme, showBackground: options.background == .panel,
                    pointScale: Float(window?.backingScaleFactor ?? 2), into: cmd, drawable: pass)
        let semaphore = inFlight
        cmd.addCompletedHandler { _ in semaphore.signal() }
        cmd.present(drawable)
        cmd.commit()
        shown = scene.items
        needsRedraw = false
    }
}
