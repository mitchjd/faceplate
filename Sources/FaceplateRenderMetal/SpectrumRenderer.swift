import Metal
import FaceplateCore

/// Draws `DrawItem.Content.cells` into the scene texture. Each segment is one instanced quad, padded so its
/// fragment shader can draw a rounded body, a hot centre, and a tight halo. `PostProcess` adds the wide bloom
/// afterwards. Which segments light, and how brightly, is decided in FaceplateCore's `CellGrid`.
@MainActor
final class SpectrumRenderer {
    private struct Cell { var uv0: SIMD2<Float>; var uv1: SIMD2<Float>; var color: SIMD4<Float> }
    private struct Uniforms { var tilt: Float; var glow: Float; var orientation: Int32; var corner: Float; var hotCore: Float }

    private static let maxCells = 128 * 64
    private static let inFlight = 3

    private let pipeline: MTLRenderPipelineState
    private let buffers: [MTLBuffer]
    private var next = 0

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
        PostProcess.addGridMask(to: desc)
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
        buffers = (0..<Self.inFlight).map { _ in
            device.makeBuffer(length: MemoryLayout<Cell>.stride * Self.maxCells, options: .storageModeShared)!
        }
    }

    func encode(_ litCells: [LitCell], tilt: Double, theme: Theme, orientation: Orientation, into encoder: MTLRenderCommandEncoder) {
        let buffer = buffers[next]
        next = (next + 1) % Self.inFlight
        let cells = buffer.contents().bindMemory(to: Cell.self, capacity: Self.maxCells)
        let count = min(litCells.count, Self.maxCells)
        for i in 0..<count {
            let c = litCells[i]
            cells[i] = Cell(uv0: [c.u0, c.v0], uv1: [c.u1, c.v1], color: c.color.simd)
        }

        var uniforms = Uniforms(tilt: Float(tilt), glow: theme.glow,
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
    // The scene, and the grid mask that shapes the background panel.
    struct Out { float4 scene [[color(0)]]; float mask [[color(1)]]; };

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

    fragment Out spectrumFragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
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
        // The mask marks where segments are, lit or not and without halos, so the panel's shape never moves.
        Out o;
        o.scene = float4(rgb * a, a);
        o.mask = in.color.a > 0.0 ? body : 0.0;
        return o;
    }
    """
}

extension RGBA {
    var simd: SIMD4<Float> { [r, g, b, a] }
}
