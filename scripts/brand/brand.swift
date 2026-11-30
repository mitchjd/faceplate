// Draws Faceplate's icon and logo with CoreGraphics. Both are dot matrices on the app's perspective floor:
// wider at the front, narrowing as it recedes. The letters use the app's own 5×7 font, so this compiles
// together with NeonCore's SegmentText.swift. Run scripts/brand/make.sh, not this file directly.
import AppKit
import CoreGraphics

struct RGB {
    var r, g, b: CGFloat
    init(_ hex: UInt32) {
        (r, g, b) = (CGFloat(hex >> 16 & 0xFF) / 255, CGFloat(hex >> 8 & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
    }
    func cg(_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

/// One dot of a matrix, in the Head Unit theme's colors.
enum Dot: Equatable {
    case ghost, lit, peak, trail

    /// On a light page a white peak cap would vanish, so it turns steel grey there.
    func color(light: Bool = false) -> RGB {
        switch self {
        case .ghost: RGB(0x9E38FF)
        case .lit: RGB(0x0DD9FF)
        case .peak: light ? RGB(0x8496AD) : RGB(0xEBF5FF)
        case .trail: RGB(0xFF2E1F)
        }
    }
}

/// Rows of dots, front row first, each `columns` wide.
struct Matrix {
    var columns: Int, rows: Int
    var dots: [Dot]
    /// Red trail light over each dot, 0...1. It draws on top, so a trail crossing a letter shows over it.
    var trails: [CGFloat]

    init(columns: Int, rows: Int) {
        (self.columns, self.rows) = (columns, rows)
        dots = Array(repeating: .ghost, count: columns * rows)
        trails = Array(repeating: 0, count: columns * rows)
    }

    subscript(x: Int, y: Int) -> Dot {
        get { dots[y * columns + x] }
        set { dots[y * columns + x] = newValue }
    }

    /// Text in the segment font, each font dot `wide` dots across, so upright strokes are that thick.
    /// `headroom` adds empty rows above the letters.
    static func text(_ text: String, wide: Int = 1, headroom: Int = 0) -> Matrix {
        let glyphs = SegmentFont.columns(text)
        var m = Matrix(columns: glyphs.count * wide, rows: SegmentFont.height + headroom)
        for (i, column) in glyphs.enumerated() {
            for dot in 0..<SegmentFont.height where column & (1 << dot) != 0 {
                for dx in 0..<wide { m[i * wide + dx, SegmentFont.height - 1 - dot] = .lit }
            }
        }
        return m
    }

    /// Drawn by hand, top row first: `#` lit, anything else unlit.
    init(art: [String]) {
        self.init(columns: art.map(\.count).max() ?? 0, rows: art.count)
        for (i, line) in art.enumerated() {
            for (x, ch) in line.enumerated() where ch == "#" { self[x, rows - 1 - i] = .lit }
        }
    }

    /// The top row's lit dots turn white, like peak caps.
    mutating func capTop() {
        for x in 0..<columns where self[x, rows - 1] == .lit { self[x, rows - 1] = .peak }
    }

    /// Red trail marks at these (column, row) places, each with `afterimages` fading copies to its left, as if
    /// it's moving right.
    mutating func trail(_ marks: [(Int, Int)], afterimages: Int) {
        for (x, y) in marks {
            for back in 0...afterimages {
                let bx = x - back
                guard bx >= 0, bx < columns, y >= 0, y < rows else { continue }
                let strength = pow(1 - CGFloat(back) / CGFloat(afterimages + 1), 1.5)
                trails[y * columns + bx] = max(trails[y * columns + bx], strength)
            }
        }
    }
}

func canvas(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx)
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ path: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// A lit dot: a soft wide halo, a tight one, the dot, then a hot centre like the app's overdriven backlight.
func glowFill(_ ctx: CGContext, _ path: CGPath, _ color: RGB, glow: CGFloat) {
    for (blur, alpha) in [(glow * 2.2, 0.55), (glow * 0.8, 0.9)] as [(CGFloat, CGFloat)] {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: blur, color: color.cg(alpha))
        ctx.addPath(path)
        ctx.setFillColor(color.cg())
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let box = path.boundingBox
    let hot = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 0.35), CGColor(gray: 1, alpha: 0)] as CFArray,
                         locations: [0, 1])!
    ctx.drawRadialGradient(hot, startCenter: CGPoint(x: box.midX, y: box.midY), startRadius: 0,
                           endCenter: CGPoint(x: box.midX, y: box.midY), endRadius: max(box.width, box.height) * 0.6,
                           options: [])
    ctx.restoreGState()
}

/// A four-cornered segment with its corners rounded, as the app draws them: a quarter of its shorter side.
func roundedQuad(_ corners: [CGPoint]) -> CGPath {
    func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    let short = min(distance(corners[0], corners[1]), distance(corners[1], corners[2]))
    let path = CGMutablePath()
    path.move(to: CGPoint(x: (corners[0].x + corners[1].x) / 2, y: (corners[0].y + corners[1].y) / 2))
    for i in 1...4 {
        path.addArc(tangent1End: corners[i % 4], tangent2End: corners[(i + 1) % 4], radius: short * 0.25)
    }
    path.closeSubpath()
    return path
}

/// Draws a matrix on a perspective floor filling `rect`: the front row spans the full width, and the far edge
/// is `tilt` narrower, with rows getting shallower as they recede. `ghost` is how strongly unlit dots show.
func draw(_ m: Matrix, in rect: CGRect, tilt: CGFloat, gapX: CGFloat = 0.22, gapY: CGFloat = 0.22, ghost: CGFloat = 0.2,
          light: Bool = false, ctx: CGContext) {
    // Rows get shallower as they recede, and the width narrows in step with height, so the floor's sides
    // are straight lines: a trapezium, as in the app.
    let k = tilt * 1.5
    func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        let rise = v * (1 + k) / (1 + k * v)
        let half = rect.width / 2 * (1 - tilt * rise)
        return CGPoint(x: rect.midX + (u - 0.5) * 2 * half, y: rect.minY + rect.height * rise)
    }
    let glow = rect.width / CGFloat(m.columns) * 0.22
    for y in 0..<m.rows {
        for x in 0..<m.columns {
            let u0 = (CGFloat(x) + gapX / 2) / CGFloat(m.columns), u1 = (CGFloat(x) + 1 - gapX / 2) / CGFloat(m.columns)
            let v0 = (CGFloat(y) + gapY / 2) / CGFloat(m.rows), v1 = (CGFloat(y) + 1 - gapY / 2) / CGFloat(m.rows)
            let path = roundedQuad([point(u0, v0), point(u1, v0), point(u1, v1), point(u0, v1)])
            let dot = m[x, y]
            if dot == .ghost {
                // The unlit grid dims toward the back, as in the app.
                ctx.addPath(path)
                ctx.setFillColor(dot.color().cg(ghost * (1 - 0.45 * CGFloat(y) / CGFloat(max(1, m.rows - 1)))))
                ctx.fillPath()
            } else {
                glowFill(ctx, path, dot.color(light: light), glow: glow)
            }
            let trail = m.trails[y * m.columns + x]
            if trail > 0, dot == .ghost {
                ctx.saveGState()
                ctx.setAlpha(trail)
                glowFill(ctx, path, Dot.trail.color(), glow: glow * trail)
                ctx.restoreGState()
            } else if trail >= 0.4 {
                // Over a lit dot only the bright end of a trail shows, in full red. A faint red over cyan would
                // mix to grey, and a dark one would read as a hole in the letter.
                glowFill(ctx, path, Dot.trail.color(), glow: glow)
            }
        }
    }
}

/// The icon's matrix: a bold F, its strokes two dots thick, white along its top, with trail marks stepping up
/// across it.
func iconMatrix() -> Matrix {
    var m = Matrix(art: [
        ".#######..",
        ".#######..",
        ".##.......",
        ".#####....",
        ".#####....",
        ".##.......",
        ".##.......",
        ".##.......",
    ])
    m.capTop()
    // Clear of the letter on its right, so no trail reads as another arm.
    m.trail([(8, 1), (9, 5)], afterimages: 2)
    return m
}

/// The icon at `size` px: the floor alone on a transparent background. `light` is for light pages: no
/// unlit grid, and grey peak caps. `backed` sets it on a plain dark rounded square on macOS's icon grid, which
/// macOS 26 expects: it puts any other shape inside a grey square.
func icon(size: Int = 1024, light: Bool = false, backed: Bool = false) -> CGImage {
    canvas(size, size) { ctx in
        let s = CGFloat(size) / 1024
        ctx.scaleBy(x: s, y: s)
        if backed {
            ctx.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185,
                               cornerHeight: 185, transform: nil))
            ctx.setFillColor(RGB(0x0E0914).cg())
            ctx.fillPath()
            draw(iconMatrix(), in: CGRect(x: 185, y: 215, width: 654, height: 560), tilt: 0.4, ctx: ctx)
        } else {
            draw(iconMatrix(), in: CGRect(x: 70, y: 150, width: 884, height: 740), tilt: 0.4,
                 ghost: light ? 0 : 0.2, light: light, ctx: ctx)
        }
    }
}

/// "FACEPLATE" on the floor in cyan, with a few top dots white like peak caps and trail marks staggered
/// across it. The letters stay mostly one color, so the word reads at a glance.
func wordmarkMatrix() -> Matrix {
    var m = Matrix.text("FACEPLATE")
    // A fixed roll picks which of the top row's dots turn white.
    let top = m.rows - 1
    for x in 0..<m.columns where m[x, top] == .lit {
        let roll = (UInt64(x + 7) &* 0x9E37_79B9_7F4A_7C15) >> 59
        if roll % 3 != 0, roll % 4 == 1 { m[x, top] = .peak }
    }
    // In the gap after each letter, at heights that step about like a bass trail.
    let gaps = (0..<m.columns).filter { x in (0..<m.rows).allSatisfy { m[x, $0] == .ghost } }
    let heights = [2, 4, 1, 5, 3, 6, 2, 4]
    m.trail(gaps.enumerated().map { ($1, heights[$0 % heights.count]) }, afterimages: 4)
    return m
}

/// The word is long and low, so less tilt than the icon still reads as a receding floor.
let wordTilt: CGFloat = 0.15
/// Width over height for the wordmark's floor. Segments lie flat, wider than tall, like the app's.
func wordAspect(_ m: Matrix) -> CGFloat { CGFloat(m.columns) / CGFloat(m.rows) * 1.65 }

/// The README header: the icon beside the wordmark on a transparent background. On a light page the faint
/// unlit grid would only look grey, so it's left out.
func banner(height: Int = 360, light: Bool) -> CGImage {
    let word = wordmarkMatrix()
    let h = CGFloat(height), ghost: CGFloat = light ? 0 : 0.2
    let wordHeight = h * 0.36, wordWidth = wordHeight * wordAspect(word)
    let width = Int(h + h * 0.05 + wordWidth + h * 0.12)
    return canvas(width, height) { ctx in
        ctx.draw(icon(size: 1024, light: light), in: CGRect(x: 0, y: 0, width: h, height: h))
        draw(word, in: CGRect(x: h * 1.05, y: (h - wordHeight) / 2, width: wordWidth, height: wordHeight),
             tilt: wordTilt, gapX: 0.2, gapY: 0.3, ghost: ghost, light: light, ctx: ctx)
    }
}

/// Writes the README's banners, the wordmark alone, and the icon at every size the Mac and Windows ask for.
@main
struct Brand {
    static func main() {
        let out = CommandLine.arguments[1]
        save(icon(), "\(out)/icon-1024.png")
        save(banner(light: false), "\(out)/banner-dark.png")
        save(banner(light: true), "\(out)/banner-light.png")
        let word = wordmarkMatrix(), h: CGFloat = 300
        save(canvas(Int(h * wordAspect(word) + 80), Int(h + 80)) { ctx in
            draw(word, in: CGRect(x: 40, y: 40, width: h * wordAspect(word), height: h), tilt: wordTilt, gapX: 0.2, gapY: 0.3, ctx: ctx)
        }, "\(out)/wordmark.png")
        for size in [16, 24, 32, 48, 64, 128, 256, 512, 1024] {
            save(icon(size: size), "\(out)/sizes/icon-\(size).png")
            save(icon(size: size, backed: true), "\(out)/mac/icon-\(size).png")
        }
    }
}

/// SegmentText.swift draws text into effects with this. Only its font is used here.
enum EffectInk { case off, lit }
