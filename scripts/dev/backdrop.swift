// Usage: swift backdrop.swift <x> <y> <width> <height>   (points, origin at the bottom left of the main screen)
// Shows a made-up desktop in a plain window: a wallpaper, a dark app window and a bright document, so recordings
// show the deck over everyday content without capturing anything real. Runs until killed.
import AppKit

let a = CommandLine.arguments.dropFirst().compactMap(Double.init)
let rect = NSRect(x: a[0], y: a[1], width: a[2], height: a[3])

final class Backdrop: NSView {
    override func draw(_ dirty: NSRect) {
        let b = bounds
        // Wallpaper: a night-sky gradient with two soft glows.
        NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.07, blue: 0.22, alpha: 1),
                            NSColor(calibratedRed: 0.20, green: 0.10, blue: 0.30, alpha: 1),
                            NSColor(calibratedRed: 0.05, green: 0.12, blue: 0.25, alpha: 1)])!.draw(in: b, angle: -35)
        for (x, y, r, color) in [(0.15, 0.85, 260.0, NSColor.systemPink), (0.85, 0.2, 320.0, NSColor.systemTeal)] {
            let c = NSPoint(x: b.width * x, y: b.height * y)
            NSGradient(starting: color.withAlphaComponent(0.25), ending: .clear)!
                .draw(fromCenter: c, radius: 0, toCenter: c, radius: r, options: [])
        }
        let (w, h) = (b.width, b.height)
        window(NSRect(x: w * 0.05, y: h * 0.4, width: w * 0.52, height: h * 0.5), dark: true)
        window(NSRect(x: w * 0.46, y: h * 0.1, width: w * 0.46, height: h * 0.58), dark: false)
        menuBar(in: b)
    }

    /// A plain menu bar strip, so the scene reads as a whole screen.
    private func menuBar(in b: NSRect) {
        NSColor(white: 0.08, alpha: 0.75).setFill()
        NSRect(x: 0, y: b.height - 26, width: b.width, height: 26).fill()
        NSColor(white: 0.85, alpha: 1).setFill()
        for (i, width) in [34.0, 30, 26, 40].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: 20 + Double(i) * 56, y: b.height - 17, width: width, height: 8), xRadius: 4, yRadius: 4).fill()
        }
    }

    /// A generic app window: title bar dots, then rows of placeholder text.
    private func window(_ r: NSRect, dark: Bool) {
        let body = NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12)
        NSColor(white: dark ? 0.13 : 0.97, alpha: 1).setFill()
        body.fill()
        NSColor(white: dark ? 0.2 : 0.88, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.maxY - 34, width: r.width, height: 34), xRadius: 12, yRadius: 12).fill()
        for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: r.minX + 14 + Double(i) * 20, y: r.maxY - 23, width: 12, height: 12)).fill()
        }
        var y = r.maxY - 66
        var row = 0
        while y > r.minY + 20 {
            let width = (r.width - 48) * [0.9, 0.7, 0.82, 0.5, 0.76, 0.64][row % 6]
            let accent = row % 4 == 0
            (accent ? NSColor.systemBlue.withAlphaComponent(dark ? 0.7 : 0.6) : NSColor(white: dark ? 0.35 : 0.72, alpha: 1)).setFill()
            NSBezierPath(roundedRect: NSRect(x: r.minX + 24, y: y, width: width, height: 9), xRadius: 4, yRadius: 4).fill()
            y -= accent ? 30 : 20
            row += 1
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
window.contentView = Backdrop()
window.hasShadow = false
window.orderFrontRegardless()
app.run()
