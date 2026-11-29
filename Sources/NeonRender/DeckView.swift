import AppKit
import MetalKit
import NeonCore

/// One deck's display. It lays out `[PlacedElement]` and asks each element's renderer to draw.
/// It only reads data: `spectrum` is pulled once per frame and nothing is written back.
@MainActor
public final class DeckView: MTKView, MTKViewDelegate {
    public var layout: [PlacedElement] { didSet { if layout != oldValue { needsRedraw = true } } }
    public var theme: Theme { didSet { if theme != oldValue { applyBackground() } } }
    public var showBackground = false { didSet { applyBackground() } }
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
    /// What the screen currently shows. When the next frame matches it, nothing is drawn or presented.
    private var shown: (frame: SpectrumFrame, effect: ActiveEffect?)?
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

    /// Labels line up with the first spectrum's bands.
    private var spectrumStyle: SpectrumStyle {
        for placed in layout { if case .spectrum(let style) = placed.element { return style } }
        return .headUnit
    }

    /// PostProcess paints the panel, so a change only needs a fresh frame.
    private func applyBackground() { needsRedraw = true }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsRedraw = true }

    public func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastTime.map { min(0.1, now - $0) } ?? 1.0 / 60
        lastTime = now
        let frame = spectrum(dt)
        let effect = self.effect(dt)
        // Silence with settled bars, no effect, and nothing fading draws the same picture again, so skip it.
        if !needsRedraw, !spectrumRenderer.isFading, let shown, shown.frame == frame, shown.effect == nil, effect == nil {
            return
        }

        inFlight.wait()
        let size = drawableSize
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = post.sceneTexture(for: size)
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        scenePass.colorAttachments[0].storeAction = .store
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let cmd = queue.makeCommandBuffer(), let encoder = cmd.makeRenderCommandEncoder(descriptor: scenePass) else {
            inFlight.signal()
            return
        }
        for placed in layout {
            // UnitRect has its origin at the bottom left. Metal viewports start at the top left.
            let r = orientation.apply(to: placed.rect)
            encoder.setViewport(MTLViewport(originX: r.x * size.width, originY: (1 - r.y - r.height) * size.height,
                                            width: r.width * size.width, height: r.height * size.height, znear: 0, zfar: 1))
            switch placed.element {
            case .spectrum(let style):
                spectrumRenderer.encode(frame, effect: effect, style: style, theme: theme, showGhost: showBackground,
                                        orientation: orientation, dt: dt, into: encoder)
            case .frequencyLabels:
                labelRenderer.encode(style: spectrumStyle, theme: theme, orientation: orientation,
                                     viewportPixels: CGSize(width: r.width * size.width, height: r.height * size.height),
                                     into: encoder)
            }
        }
        encoder.endEncoding()
        post.encode(look: theme.look, theme: theme, showBackground: showBackground,
                    pointScale: Float(window?.backingScaleFactor ?? 2), into: cmd, drawable: pass)
        let semaphore = inFlight
        cmd.addCompletedHandler { _ in semaphore.signal() }
        cmd.present(drawable)
        cmd.commit()
        shown = (frame, effect)
        needsRedraw = false
    }
}
