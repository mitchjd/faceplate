import AppKit
import SwiftUI

let bands = 32, rows = 20, tilt = 0.45

func fakeLevels(_ t: Double) -> [Double] {
    (0..<bands).map { i in
        let x = Double(i) / Double(bands)
        let v = 0.55 + 0.35 * sin(t * 3.1 + x * 9) * cos(t * 1.7 - x * 4) + 0.1 * sin(t * 11 + Double(i))
        return min(1, max(0, v * (1.1 - x * 0.5)))
    }
}

// u across 0...1, v up 0...1. The floor narrows and rows shrink toward the top.
func project(_ u: Double, _ v: Double, in size: CGSize) -> CGPoint {
    let y = (v - tilt * v * v / 2) / (1 - tilt / 2)
    let width = size.width * 0.9 * (1 - tilt * 0.6 * y)
    return CGPoint(x: size.width / 2 + (u - 0.5) * width, y: size.height * 0.95 - y * size.height * 0.88)
}

func cellPath(_ b: Int, _ r: Int, _ size: CGSize) -> Path {
    let u0 = (Double(b) + 0.12) / Double(bands), u1 = (Double(b) + 0.88) / Double(bands)
    let v0 = (Double(r) + 0.15) / Double(rows), v1 = (Double(r) + 0.85) / Double(rows)
    var p = Path()
    p.move(to: project(u0, v0, in: size))
    p.addLine(to: project(u1, v0, in: size))
    p.addLine(to: project(u1, v1, in: size))
    p.addLine(to: project(u0, v1, in: size))
    p.closeSubpath()
    return p
}

let cyan = Color(red: 0.2, green: 0.95, blue: 1.0)
let red = Color(red: 1.0, green: 0.25, blue: 0.2)

struct Deck: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { tl in
            let levels = fakeLevels(tl.date.timeIntervalSinceReferenceDate)
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.03)))
                var lit = Path(), ghost = Path(), peaks = Path()
                for b in 0..<bands {
                    let n = Int(levels[b] * Double(rows))
                    for r in 0..<rows { r < n ? lit.addPath(cellPath(b, r, size)) : ghost.addPath(cellPath(b, r, size)) }
                    peaks.addPath(cellPath(b, min(rows - 1, n + 1), size))
                }
                ctx.fill(ghost, with: .color(cyan.opacity(0.07)))
                ctx.drawLayer { g in
                    g.addFilter(.blur(radius: 6))
                    g.fill(lit, with: .color(cyan.opacity(0.9)))
                    g.fill(peaks, with: .color(red))
                }
                ctx.fill(lit, with: .color(cyan))
                ctx.fill(peaks, with: .color(red))
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let panel = NSPanel(contentRect: NSRect(x: 200, y: 200, width: 600, height: 200),
                    styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
panel.level = .floating
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
panel.isMovableByWindowBackground = true
panel.contentView = NSHostingView(rootView: Deck())
panel.orderFrontRegardless()
app.run()
