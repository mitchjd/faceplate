import Metal
import NeonCore

/// Draws `DisplayElement.spectrum` as lit segments into the scene texture. Each segment is one instanced
/// quad, padded so its fragment shader can draw a rounded body, a hot centre, and a tight halo.
/// `PostProcess` adds the wide bloom afterwards.
@MainActor
final class SpectrumRenderer {
    private struct Cell { var uv0: SIMD2<Float>; var uv1: SIMD2<Float>; var color: SIMD4<Float> }
    private struct Uniforms { var tilt: Float; var glow: Float; var orientation: Int32; var corner: Float; var hotCore: Float }

    private static let maxCells = 128 * 64
    private static let inFlight = 3

    private let pipeline: MTLRenderPipelineState
    private let buffers: [MTLBuffer]
    private var next = 0
    /// Each segment's current color, with alpha as brightness. Switched-off segments fade by `look.afterglow`.
    private var glowState: [SIMD4<Float>] = []
    private var gridSize = (bands: 0, rows: 0)

    /// True while any segment is still fading, so the view keeps drawing even when the audio is steady.
    private(set) var isFading = false

    init(device: MTLDevice, pixelFormat: MTLPixelFormat) throws {
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "spectrumVertex")
        desc.fragmentFunction = library.makeFunction(name: "spectrumFragment")
        let att = desc.colorAttachments[0]!
        att.pixelFormat = pixelFormat
        att.isBlendingEnabled = true
        att.sourceRGBBlendFactor = .one
        att.destinationRGBBlendFactor = .one
        att.sourceAlphaBlendFactor = .one
        att.destinationAlphaBlendFactor = .one
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
        buffers = (0..<Self.inFlight).map { _ in
            device.makeBuffer(length: MemoryLayout<Cell>.stride * Self.maxCells, options: .storageModeShared)!
        }
    }

    /// `showGhost` draws the unlit cells. Without a background they would read as a grey smear over the desktop.
    /// Cells an effect lights take its accent color, over whatever the audio drew there.
    func encode(_ frame: SpectrumFrame, effect: ActiveEffect?, style: SpectrumStyle, theme: Theme, showGhost: Bool,
                orientation: Orientation, dt: Double, into encoder: MTLRenderCommandEncoder) {
        let bands = min(style.bands, frame.levels.count), rows = style.rows
        if gridSize != (bands, rows) {
            gridSize = (bands, rows)
            glowState = Array(repeating: .zero, count: bands * rows)
        }
        let buffer = buffers[next]
        next = (next + 1) % Self.inFlight
        let cells = buffer.contents().bindMemory(to: Cell.self, capacity: Self.maxCells)
        let lit = theme.lit.simd, peak = theme.peak.simd, ghost = theme.ghost.simd
        let accents = [theme.accents.first ?? theme.peak, theme.accents.last ?? theme.peak].map(\.simd)
        let fade = theme.look.afterglow > 0 ? Float(exp(-dt / theme.look.afterglow)) : 0
        let halfGapX = Float(style.gapX / 2), halfGapY = Float(style.gapY / 2)
        var count = 0
        var fading = false

        for b in 0..<bands {
            let litRows = Int((frame.levels[b] * Float(rows)).rounded())
            let peakRow = frame.peaks[b] > 0.02 ? min(rows - 1, max(litRows, Int(frame.peaks[b] * Float(rows)))) : -1
            let u0 = (Float(b) + halfGapX) / Float(bands), u1 = (Float(b) + 1 - halfGapX) / Float(bands)
            for r in 0..<rows {
                let accent = effect.map { EffectPattern.accent($0, band: b, row: r, bands: bands, rows: rows) } ?? 0
                let target: SIMD4<Float> = accent > 0 ? accents[accent - 1] : r == peakRow ? peak : r < litRows ? lit : .zero

                // A segment lights instantly and fades slowly, like a real backlit display.
                let i = b * rows + r
                var current = glowState[i]
                if target.w > 0 {
                    current = target
                } else if current.w > 0 {
                    current.w *= fade
                    if current.w < 0.02 { current = .zero } else { fading = true }
                }
                glowState[i] = current

                let color: SIMD4<Float> = showGhost && current.w < ghost.w ? ghost : current
                guard color.w > 0, count < Self.maxCells else { continue }
                let v0 = (Float(r) + halfGapY) / Float(rows), v1 = (Float(r) + 1 - halfGapY) / Float(rows)
                cells[count] = Cell(uv0: [u0, v0], uv1: [u1, v1], color: color)
                count += 1
            }
        }
        isFading = fading

        var uniforms = Uniforms(tilt: Float(style.tilt), glow: theme.glow,
                                orientation: Int32(Orientation.allCases.firstIndex(of: orientation)!),
                                corner: theme.look.cornerRadius, hotCore: theme.look.hotCore)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Cell { float2 uv0; float2 uv1; float4 color; };
    struct Uniforms { float tilt; float glow; int orientation; float corner; float hotCore; };
    struct VOut { float4 pos [[position]]; float2 local; float4 color; };

    // u runs across, v runs up. The floor narrows and rows shrink toward the far edge.
    float2 project(float2 uv, float tilt) {
        float y = (uv.y - tilt * uv.y * uv.y / 2) / (1 - tilt / 2);
        float width = 0.9 * (1 - tilt * 0.6 * y);
        return float2((uv.x - 0.5) * width * 2, -0.9 + y * 1.76);
    }

    // Matches Orientation.allCases: up, right, down, left. Each turns the direction bars grow.
    float2 rotate(float2 p, int orientation) {
        switch (orientation) {
            case 1: return float2(p.y, -p.x);
            case 2: return float2(-p.x, -p.y);
            case 3: return float2(-p.y, p.x);
            default: return p;
        }
    }

    vertex VOut spectrumVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                               constant Cell *cells [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        Cell c = cells[iid];
        float2 corner = float2(vid & 1, vid >> 1);
        float pad = 0.6;
        float2 local = mix(float2(-1 - pad), float2(1 + pad), corner);
        float2 uv = mix(c.uv0, c.uv1, local * 0.5 + 0.5);
        VOut o;
        o.pos = float4(rotate(project(uv, u.tilt), u.orientation), 0, 1);
        o.local = local;
        o.color = c.color;
        return o;
    }

    fragment float4 spectrumFragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        // Rounded-rectangle distance: negative inside the segment, positive outside.
        float r = clamp(u.corner, 0.0, 1.0);
        float2 q = abs(in.local) - (1.0 - r);
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        float aa = fwidth(d);
        float body = 1.0 - smoothstep(-aa, aa, d);
        float halo = exp(-max(d, 0.0) * 4.0) * u.glow;

        // Lit segments, but not the faint unlit grid, whiten toward their centre.
        float3 rgb = in.color.rgb;
        float lit = step(0.3, in.color.a);
        float centre = 1.0 - clamp(length(in.local * float2(0.8, 1.0)), 0.0, 1.0);
        rgb = mix(rgb, float3(1.0), u.hotCore * centre * centre * centre * lit);

        float a = in.color.a * max(body, halo);
        return float4(rgb * a, a);
    }
    """
}

extension RGBA {
    var simd: SIMD4<Float> { [r, g, b, a] }
}
