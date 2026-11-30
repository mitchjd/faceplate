import Metal
import MetalPerformanceShaders
import FaceplateCore

/// Turns the scene of lit segments into the final neon picture:
/// 1. A half-size copy of the scene is blurred into a wide bloom.
/// 2. The scene, the bloom, scanlines, and (with the background on) the glass panel combine into the drawable.
/// The pass order is the head-unit look. `Look` tunes each pass.
///
/// The panel is not a rectangle: it covers wherever the blurred scene has any light, which with the background on
/// includes FaceplateCore's unlit grid. So it takes the floor's slanted shape and fades out softly past it.
/// A Windows renderer draws it the same way.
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

    private let device: MTLDevice
    private let composite: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let downscale: MPSImageBilinearScale
    private var blur: (sigma: Float, kernel: MPSImageGaussianBlur)?
    private var targets: (size: CGSize, scene: MTLTexture, half: MTLTexture, bloom: MTLTexture)?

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

    /// The texture segments are drawn into this frame. It is recreated when the drawable size changes.
    func sceneTexture(for size: CGSize) -> MTLTexture {
        if let targets, targets.size == size { return targets.scene }
        let scene = makeTexture(width: Int(size.width), height: Int(size.height))
        let half = makeTexture(width: max(1, Int(size.width) / 2), height: max(1, Int(size.height) / 2))
        let bloom = makeTexture(width: half.width, height: half.height)
        targets = (size, scene, half, bloom)
        return scene
    }

    /// `pointScale` is pixels per point, so the bloom keeps its size on Retina and non-Retina screens.
    func encode(look: Look, theme: Theme, showBackground: Bool, pointScale: Float,
                into commandBuffer: MTLCommandBuffer, drawable pass: MTLRenderPassDescriptor) {
        guard let targets else { return }
        // The panel's shape comes from the blur, so it runs with the background on even when bloom is off.
        if look.bloom > 0 || showBackground {
            downscale.encode(commandBuffer: commandBuffer, sourceTexture: targets.scene, destinationTexture: targets.half)
            // The blur runs on the half-size copy, so its sigma is in half-size pixels.
            let sigma = max(0.5, look.bloomRadius * pointScale / 2)
            if blur?.sigma != sigma { blur = (sigma, MPSImageGaussianBlur(device: device, sigma: sigma)) }
            blur!.kernel.edgeMode = .zero
            blur!.kernel.encode(commandBuffer: commandBuffer, sourceTexture: targets.half, destinationTexture: targets.bloom)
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
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func makeTexture(width: Int, height: Int) -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.scenePixelFormat, width: width,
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
                                      texture2d<float> bloom [[texture(1)]], sampler s [[sampler(0)]],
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

        // Dark glass behind the floor: it covers wherever the blurred scene has light, and fades out with it,
        // so it follows the floor's shape. A soft diagonal sheen across the top and darker edges.
        // The panel is solid well inside the window, so it needs a steeper fade than the bloom to reach the edge clear.
        float cover = smoothstep(0.0, 0.05, blurred.a) * edge * edge;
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
