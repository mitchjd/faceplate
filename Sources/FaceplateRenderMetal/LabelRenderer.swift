import AppKit
import Metal
import FaceplateCore

/// Draws `DrawItem.Content.labels`: text under the spectrum's bands, drawn into the scene so it
/// glows with the bars. FaceplateCore decides the text and positions. The text is rasterised once into a mask texture and redrawn only when its size
/// or labels change.
@MainActor
final class LabelRenderer {
    private struct Uniforms { var color: SIMD4<Float>; var orientation: Int32 }
    private struct Key: Equatable { var width: Int; var height: Int; var texts: [String]; var positions: [Double] }

    private let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    private var mask: (key: Key, texture: MTLTexture)?

    init(device: MTLDevice, pixelFormat: MTLPixelFormat) throws {
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "labelVertex")
        desc.fragmentFunction = library.makeFunction(name: "labelFragment")
        let att = desc.colorAttachments[0]!
        att.pixelFormat = pixelFormat
        att.isBlendingEnabled = true
        att.sourceRGBBlendFactor = .one
        att.destinationRGBBlendFactor = .one
        att.sourceAlphaBlendFactor = .one
        att.destinationAlphaBlendFactor = .one
        PostProcess.addGridMask(to: desc)
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
    }

    /// `viewportPixels` is the element's on-screen size. In vertical orientations the text is laid out
    /// in the deck's own unrotated space and turned with the deck.
    func encode(_ labels: [FrequencyLabel], theme: Theme, orientation: Orientation, viewportPixels: CGSize,
                into encoder: MTLRenderCommandEncoder) {
        let deckSize = orientation.isVertical
            ? CGSize(width: viewportPixels.height, height: viewportPixels.width) : viewportPixels
        let key = Key(width: Int(deckSize.width), height: Int(deckSize.height),
                      texts: labels.map(\.text), positions: labels.map(\.u))
        guard key.width > 0, key.height > 0 else { return }
        if mask?.key != key { mask = (key, rasterise(labels, key: key)) }

        let lit = theme.brightLit
        var uniforms = Uniforms(color: [lit.r, lit.g, lit.b, 0.85],
                                orientation: Int32(Orientation.allCases.firstIndex(of: orientation)!))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(mask!.texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Draws white text into an 8-bit mask. Positions follow the spectrum floor's front edge, which spans
    /// the middle 90% of the deck's width.
    private func rasterise(_ labels: [FrequencyLabel], key: Key) -> MTLTexture {
        let w = key.width, h = key.height
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let font = NSFont.monospacedSystemFont(ofSize: CGFloat(h) * 0.62, weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .kern: CGFloat(h) * 0.02]
            for label in labels {
                let text = NSAttributedString(string: label.text, attributes: attributes)
                let size = text.size()
                let x = (0.05 + 0.9 * label.u) * Double(w) - size.width / 2
                let clampedX = min(max(0, x), Double(w) - size.width)
                text.draw(at: NSPoint(x: clampedX, y: (Double(h) - size.height) / 2))
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        let texture = device.makeTexture(descriptor: desc)!
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w)
        return texture
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float4 color; int orientation; };
    struct VOut { float4 pos [[position]]; float2 uv; };

    // Matches Orientation.allCases: up, right, down, left.
    float2 rotate(float2 p, int orientation) {
        switch (orientation) {
            case 1: return float2(p.y, -p.x);
            case 2: return float2(-p.x, -p.y);
            case 3: return float2(-p.y, p.x);
            default: return p;
        }
    }

    vertex VOut labelVertex(uint vid [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
        float2 corner = float2(vid & 1, vid >> 1);
        VOut o;
        o.pos = float4(rotate(corner * 2.0 - 1.0, u.orientation), 0, 1);
        o.uv = float2(corner.x, 1.0 - corner.y);
        return o;
    }

    // The labels also go into the grid mask, so the panel reaches under them.
    struct Out { float4 scene [[color(0)]]; float mask [[color(1)]]; };

    fragment Out labelFragment(VOut in [[stage_in]], texture2d<float> mask [[texture(0)]],
                               constant Uniforms &u [[buffer(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_zero);
        float coverage = mask.sample(s, in.uv).r;
        float a = coverage * u.color.a;
        Out o;
        o.scene = float4(u.color.rgb * a, a);
        o.mask = coverage;
        return o;
    }
    """
}
