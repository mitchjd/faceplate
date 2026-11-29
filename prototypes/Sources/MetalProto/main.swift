import AppKit
import MetalKit

let bands = 32, rows = 20

// One instanced quad per cell. Each quad is padded so the fragment shader can draw its own glow,
// so the whole frame is one draw call with additive blending and no blur pass.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Cell { float2 uv0; float2 uv1; float4 color; };
struct VOut { float4 pos [[position]]; float2 local; float2 halfSize; float4 color; };

constant float tilt = 0.45;

float2 project(float2 uv) {
    float y = (uv.y - tilt * uv.y * uv.y / 2) / (1 - tilt / 2);
    float width = 0.9 * (1 - tilt * 0.6 * y);
    return float2((uv.x - 0.5) * width * 2, -0.9 + y * 1.76);
}

vertex VOut vmain(uint vid [[vertex_id]], uint iid [[instance_id]], constant Cell *cells [[buffer(0)]]) {
    Cell c = cells[iid];
    float2 corner = float2(vid & 1, vid >> 1);
    float pad = 0.6;
    float2 local = mix(float2(-1 - pad), float2(1 + pad), corner);
    float2 uv = mix(c.uv0, c.uv1, local * 0.5 + 0.5);
    VOut o;
    o.pos = float4(project(uv), 0, 1);
    o.local = local;
    o.halfSize = float2(1);
    o.color = c.color;
    return o;
}

fragment float4 fmain(VOut in [[stage_in]]) {
    float2 d = max(abs(in.local) - in.halfSize, 0);
    float dist = length(d);
    float core = dist <= 0 ? 1.0 : 0.0;
    float glow = exp(-dist * 4.5) * 0.45;
    float a = in.color.a * max(core, glow);
    return float4(in.color.rgb * a, a);
}
"""

struct Cell { var uv0: SIMD2<Float>; var uv1: SIMD2<Float>; var color: SIMD4<Float> }

func fakeLevels(_ t: Double) -> [Double] {
    (0..<bands).map { i in
        let x = Double(i) / Double(bands)
        let v = 0.55 + 0.35 * sin(t * 3.1 + x * 9) * cos(t * 1.7 - x * 4) + 0.1 * sin(t * 11 + Double(i))
        return min(1, max(0, v * (1.1 - x * 0.5)))
    }
}

final class Renderer: NSObject, MTKViewDelegate {
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let buffer: MTLBuffer
    let start = CACurrentMediaTime()

    init(view: MTKView) {
        let device = view.device!
        queue = device.makeCommandQueue()!
        let lib = try! device.makeLibrary(source: shaderSource, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "vmain")
        desc.fragmentFunction = lib.makeFunction(name: "fmain")
        let att = desc.colorAttachments[0]!
        att.pixelFormat = view.colorPixelFormat
        att.isBlendingEnabled = true
        att.sourceRGBBlendFactor = .one
        att.destinationRGBBlendFactor = .one
        att.sourceAlphaBlendFactor = .one
        att.destinationAlphaBlendFactor = .one
        pipeline = try! device.makeRenderPipelineState(descriptor: desc)
        buffer = device.makeBuffer(length: MemoryLayout<Cell>.stride * bands * (rows + 1))!
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let levels = fakeLevels(CACurrentMediaTime() - start)
        let cells = buffer.contents().bindMemory(to: Cell.self, capacity: bands * (rows + 1))
        var count = 0
        for b in 0..<bands {
            let n = Int(levels[b] * Double(rows))
            func put(_ r: Int, _ color: SIMD4<Float>) {
                let u0 = (Float(b) + 0.12) / Float(bands), u1 = (Float(b) + 0.88) / Float(bands)
                let v0 = (Float(r) + 0.15) / Float(rows), v1 = (Float(r) + 0.85) / Float(rows)
                cells[count] = Cell(uv0: [u0, v0], uv1: [u1, v1], color: color)
                count += 1
            }
            for r in 0..<rows { put(r, r < n ? [0.2, 0.95, 1, 1] : [0.2, 0.95, 1, 0.07]) }
            put(min(rows - 1, n + 1), [1, 0.25, 0.2, 1])
        }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(), let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBuffer(buffer, offset: 0, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let panel = NSPanel(contentRect: NSRect(x: 200, y: 450, width: 600, height: 200),
                    styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
panel.level = .floating
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
panel.isMovableByWindowBackground = true
let view = MTKView(frame: panel.contentRect(forFrameRect: panel.frame), device: MTLCreateSystemDefaultDevice())
view.clearColor = MTLClearColor(red: 0.03, green: 0.03, blue: 0.03, alpha: 1)
view.preferredFramesPerSecond = 60
let renderer = Renderer(view: view)
view.delegate = renderer
panel.contentView = view
panel.orderFrontRegardless()
app.run()
