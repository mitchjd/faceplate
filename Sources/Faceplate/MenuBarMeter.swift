import AppKit
import FaceplateCore

/// Draws the menu bar icon: the plain chart symbol, or a tiny live spectrum in the theme's colors.
/// Frames arrive up to 60 times a second. The icon redraws at most 20 times a second, and only
/// when a column changes height.
@MainActor
final class MenuBarMeter {
    private static let rows = 6, height: CGFloat = 16
    private static let columnWidth: CGFloat = 2.6, gapX: CGFloat = 1.0, gapY: CGFloat = 0.9

    private let button: NSStatusBarButton
    private let icon = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "Faceplate")
    private var shown: [MiniMeter.Column]?
    private var lastDraw: CFTimeInterval = 0

    init(button: NSStatusBarButton) {
        self.button = button
        showIcon()
    }

    func showIcon() {
        guard shown != nil || button.image == nil else { return }
        shown = nil
        button.image = icon
    }

    func show(_ frame: SpectrumFrame, theme: Theme, width: MenuBarWidth) {
        let now = CACurrentMediaTime()
        guard now - lastDraw >= 1.0 / 20 else { return }
        let columns = MiniMeter.columns(frame, count: width.columns, rows: Self.rows)
        guard columns != shown else { return }
        shown = columns
        lastDraw = now
        let lit = NSColor(theme.brightLit), peak = NSColor(theme.peak)
        let n = CGFloat(columns.count)
        let size = NSSize(width: n * Self.columnWidth + (n - 1) * Self.gapX, height: Self.height)
        button.image = NSImage(size: size, flipped: false) { rect in
            Self.draw(columns, lit: lit, peak: peak, in: rect)
            return true
        }
    }

    /// Segmented columns with a soft glow, like the deck. Unlit segments stay faintly visible,
    /// so the meter keeps its shape in silence.
    private static func draw(_ columns: [MiniMeter.Column], lit: NSColor, peak: NSColor, in rect: NSRect) {
        let w = columnWidth
        let h = (rect.height - gapY * CGFloat(rows - 1)) / CGFloat(rows)
        func cell(_ c: Int, _ r: Int) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: CGFloat(c) * (w + gapX), y: CGFloat(r) * (h + gapY), width: w, height: h),
                         xRadius: 0.5, yRadius: 0.5)
        }

        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        for (c, column) in columns.enumerated() {
            for r in 0..<rows where r >= column.lit && r != column.peak { cell(c, r).fill() }
        }

        // The lit cells glow as one layer, so the blur runs once instead of once per cell.
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setShadow(offset: .zero, blur: 2, color: lit.withAlphaComponent(0.8).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        for (c, column) in columns.enumerated() {
            for r in 0..<rows where r < column.lit || r == column.peak {
                (r == column.peak ? peak : lit).setFill()
                cell(c, r).fill()
            }
        }
        ctx.endTransparencyLayer()
    }
}

extension NSColor {
    convenience init(_ c: RGBA) {
        self.init(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
    }
}
