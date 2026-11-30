// Usage: swift menubar.swift <menu.png> <icon frame.png> <out.png>
// Draws the still part of the README's menu bar picture: a wallpaper, a made-up menu bar with placeholder items,
// a gap for Faceplate's live icon (overlaid afterwards from a recording) and Faceplate's real menu below it.
// The bar takes the recorded icon's own background shading, so the live icon blends into it.
// Prints the icon's position as "x y" in pixels.
import AppKit

let args = CommandLine.arguments
let menu = NSImage(contentsOfFile: args[1])!.representations[0] as! NSBitmapImageRep
let icon = NSImage(contentsOfFile: args[2])!.representations[0] as! NSBitmapImageRep
let (iconW, iconH) = (Double(icon.pixelsWide), Double(icon.pixelsHigh))
// The recorded bar shades from top to bottom. The made-up bar copies that shading.
let barTop = icon.colorAt(x: 1, y: 1)!, barBottom = icon.colorAt(x: 1, y: icon.pixelsHigh - 2)!
let (menuW, menuH) = (Double(menu.pixelsWide), Double(menu.pixelsHigh))
let width = 1000.0, barH = iconH, iconX = 420.0
let height = barH + 14 + menuH + 50

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let b = NSRect(x: 0, y: 0, width: width, height: height)
NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.07, blue: 0.22, alpha: 1),
                    NSColor(calibratedRed: 0.20, green: 0.10, blue: 0.30, alpha: 1),
                    NSColor(calibratedRed: 0.05, green: 0.12, blue: 0.25, alpha: 1)])!.draw(in: b, angle: -35)
// The menu bar, with placeholder app menus on the left and status items on the right.
NSGradient(starting: barBottom, ending: barTop)!.draw(in: NSRect(x: 0, y: height - barH, width: width, height: barH), angle: 90)
NSColor(white: 0.85, alpha: 1).setFill()
for (i, w) in [48.0, 42, 38].enumerated() {
    NSBezierPath(roundedRect: NSRect(x: 36 + Double(i) * 72, y: height - barH / 2 - 7, width: w, height: 14), xRadius: 7, yRadius: 7).fill()
}
for x in [iconX - 110, iconX - 60, iconX + iconW + 30, iconX + iconW + 80, iconX + iconW + 130] {
    NSBezierPath(roundedRect: NSRect(x: x, y: height - barH / 2 - 13, width: 26, height: 26), xRadius: 7, yRadius: 7).fill()
}
NSBezierPath(roundedRect: NSRect(x: width - 150, y: height - barH / 2 - 7, width: 120, height: 14), xRadius: 7, yRadius: 7).fill()
// Faceplate's menu, just under its icon.
let menuImage = NSImage(size: NSSize(width: menuW, height: menuH))
menuImage.addRepresentation(menu)
menuImage.draw(in: NSRect(x: iconX, y: height - barH - 14 - menuH, width: menuW, height: menuH))
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
print(Int(iconX), 0)
