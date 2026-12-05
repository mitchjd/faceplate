import Metal
import MetalPerformanceShaders
import FaceplateCore

/// Turns the scene of lit segments into the final neon picture:
/// 1. A half-size copy of the scene is blurred into a wide bloom.
/// 2. The scene, the bloom, scanlines, and (with Background set to Panel) the glass panel combine into the drawable.
/// The pass order is the head-unit look. `Look` tunes each pass.
///
/// The panel is not a rectangle: it covers the blurred grid mask, which marks every segment, lit or unlit, and the
/// labels. So it takes the floor's slanted shape and fades out softly past it, and doesn't move with what is lit.
/// The Windows renderer draws it the same way.
///
/// With Background set to Unlit Cells there's no panel: FaceplateCore draws the unlit grid and this pass adds nothing.
@MainActor
final class PostProcess {
    private struct Uniforms {
        var background: SIMD4<Float>
        var showBackground: Int32
        var bloom: Float
        var scanlines: Float
        var glass: Float
        var scanlinePeriod: Float
        var edgeFade: Float
    }

    static let scenePixelFormat = MTLPixelFormat.rgba16Float
    /// The grid mask: how much of each pixel a segment or label covers.
    static let maskPixelFormat = MTLPixelFormat.r16Float

    /// Segments and labels draw into the grid mask as a second target. It is added up like the scene.
    static func addGridMask(to desc: MTLRenderPipelineDescriptor) {
        let att = desc.colorAttachments[1]!
        att.pixelFormat = maskPixelFormat
        att.isBlendingEnabled = true
        att.sourceRGBBlendFactor = .one
        att.destinationRGBBlendFactor = .one
    }

    private let device: MTLDevice
    private let composite: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let downscale: MPSImageBilinearScale
    private var blur: (sigma: Float, kernel: MPSImageGaussianBlur)?
    private var targets: (size: CGSize, scene: MTLTexture, half: MTLTexture, bloom: MTLTexture,
                          mask: MTLTexture, maskHalf: MTLTexture, maskBlur: MTLTexture)?
    /// The panel's edge is as soft as the Head Unit look's bloom, whatever the theme's bloom radius.
    private var maskBlur: (sigma: Float, kernel: MPSImageGaussianBlur)?
    static let panelSoftness: Float = 12

    init(device: MTLDevice, drawablePixelFormat: MTLPixelFormat) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "fullscreenVertex")
        desc.fragmentFunction = library.makeFunction(name: "compositeFragment")
        desc.colorAttachments[0].pixelFormat = drawablePixelFormat
        composite = try device.makeRenderPipelineState(descriptor: desc)
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.sAddressMode = .clampToZero
        s.tAddressMode = .clampToZero
        sampler = device.makeSamplerState(descriptor: s)!
        downscale = MPSImageBilinearScale(device: device)
    }

    /// The textures segments are drawn into this frame: the scene and the grid mask. They are recreated when the
    /// drawable size changes.
    func sceneTextures(for size: CGSize) -> (scene: MTLTexture, mask: MTLTexture) {
        if let targets, targets.size == size { return (targets.scene, targets.mask) }
        let (w, h) = (Int(size.width), Int(size.height))
        let (hw, hh) = (max(1, w / 2), max(1, h / 2))
        let scene = makeTexture(width: w, height: h)
        let half = makeTexture(width: hw, height: hh)
        let bloom = makeTexture(width: hw, height: hh)
        let mask = makeTexture(width: w, height: h, format: Self.maskPixelFormat)
        let maskHalf = makeTexture(width: hw, height: hh, format: Self.maskPixelFormat)
        let maskBlurred = makeTexture(width: hw, height: hh, format: Self.maskPixelFormat)
        targets = (size, scene, half, bloom, mask, maskHalf, maskBlurred)
        return (scene, mask)
    }

    /// `pointScale` is pixels per point, so the bloom keeps its size on Retina and non-Retina screens.
    func encode(look: Look, theme: Theme, showBackground: Bool, pointScale: Float,
                into commandBuffer: MTLCommandBuffer, drawable pass: MTLRenderPassDescriptor) {
        guard let targets else { return }
        if look.bloom > 0 {
            downscale.encode(commandBuffer: commandBuffer, sourceTexture: targets.scene, destinationTexture: targets.half)
            // The blur runs on the half-size copy, so its sigma is in half-size pixels.
            let sigma = max(0.5, look.bloomRadius * pointScale / 2)
            if blur?.sigma != sigma { blur = (sigma, MPSImageGaussianBlur(device: device, sigma: sigma)) }
            blur!.kernel.edgeMode = .zero
            blur!.kernel.encode(commandBuffer: commandBuffer, sourceTexture: targets.half, destinationTexture: targets.bloom)
        }
        if showBackground {
            downscale.encode(commandBuffer: commandBuffer, sourceTexture: targets.mask, destinationTexture: targets.maskHalf)
            let sigma = max(0.5, Self.panelSoftness * pointScale / 2)
            if maskBlur?.sigma != sigma { maskBlur = (sigma, MPSImageGaussianBlur(device: device, sigma: sigma)) }
            maskBlur!.kernel.edgeMode = .zero
            maskBlur!.kernel.encode(commandBuffer: commandBuffer, sourceTexture: targets.maskHalf,
                                    destinationTexture: targets.maskBlur)
        }

        pass.colorAttachments[0].loadAction = .dontCare
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let bg = theme.background
        var uniforms = Uniforms(background: [bg.r, bg.g, bg.b, bg.a], showBackground: showBackground ? 1 : 0,
                                bloom: look.bloom, scanlines: look.scanlines, glass: look.glass,
                                scanlinePeriod: 3 * pointScale, edgeFade: max(1, look.bloomRadius * pointScale))
        encoder.setRenderPipelineState(composite)
        encoder.setFragmentTexture(targets.scene, index: 0)
        encoder.setFragmentTexture(targets.bloom, index: 1)
        encoder.setFragmentTexture(targets.maskBlur, index: 2)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func makeTexture(width: Int, height: Int, format: MTLPixelFormat = scenePixelFormat) -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width,
                                                            height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        desc.storageMode = .private
        return device.makeTexture(descriptor: desc)!
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float4 background; int showBackground; float bloom; float scanlines; float glass; float scanlinePeriod; float edgeFade; };
    struct VOut { float4 pos [[position]]; float2 uv; };

    // One triangle that covers the screen.
    vertex VOut fullscreenVertex(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VOut o;
        o.pos = float4(p * 2.0 - 1.0, 0, 1);
        o.uv = float2(p.x, 1.0 - p.y);
        return o;
    }

    fragment float4 compositeFragment(VOut in [[stage_in]], texture2d<float> scene [[texture(0)]],
                                      texture2d<float> bloom [[texture(1)]], texture2d<float> grid [[texture(2)]],
                                      sampler s [[sampler(0)]],
                                      constant Uniforms &u [[buffer(0)]]) {
        // The bloom fades out toward the window's edges, so a wide glow trails off instead of being cut in a line.
        float2 size = float2(scene.get_width(), scene.get_height());
        float2 inside = min(in.pos.xy, size - in.pos.xy);
        float edge = smoothstep(0.0, u.edgeFade, min(inside.x, inside.y));
        float4 blurred = bloom.sample(s, in.uv);
        float4 lit = scene.sample(s, in.uv) + blurred * u.bloom * edge;

        // Values past 1 come from overlapping glow. Push them toward white instead of clipping the hue.
        float hot = max(max(lit.r, lit.g), lit.b);
        if (hot > 1.0) {
            lit.rgb = mix(lit.rgb / hot, float3(1.0), clamp((hot - 1.0) * 0.15, 0.0, 0.35));
        }

        // Faint horizontal lines, a few pixels apart, like the display's row structure.
        float line = 0.5 + 0.5 * cos(in.pos.y * 6.2831853 / u.scanlinePeriod);
        lit.rgb *= 1.0 - u.scanlines * line;
        float a = clamp(lit.a, 0.0, 1.0);

        if (u.showBackground == 0) {
            // Premultiplied. Light brighter than its own alpha adds onto the desktop, the way a glow should.
            return float4(lit.rgb, a);
        }

        // Dark glass behind the floor: it covers the blurred grid mask and fades out with it, so it follows the
        // floor's shape and stays put while the bars move. A soft diagonal sheen across the top and darker edges.
        // The panel is solid well inside the window, so it needs a steeper fade than the bloom to reach the edge clear.
        float cover = smoothstep(0.0, 0.3, grid.sample(s, in.uv).r) * edge * edge;
        float3 panel = u.background.rgb;
        float2 c = in.uv - 0.5;
        float vignette = 1.0 - dot(c, c) * 1.2 * u.glass;
        float sheen = smoothstep(0.55, 0.0, in.uv.y + in.uv.x * 0.25) * 0.09 * u.glass;
        panel = panel * vignette + sheen;
        // Premultiplied: the panel covers what the lit segments leave uncovered.
        float back = cover * (1.0 - a);
        return float4(panel * back + lit.rgb, a + back);
    }
    """
}
