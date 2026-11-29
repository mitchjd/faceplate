// Usage: swift stitch.swift a.png b.png ... out.png. Joins images side by side, for before/after comparisons.
import AppKit
let paths = Array(CommandLine.arguments.dropFirst().dropLast())
let images = paths.compactMap { NSImage(contentsOfFile: $0) }
let reps = images.map { $0.representations[0] }
let w = reps.map { $0.pixelsWide }.reduce(0, +) + 8 * (reps.count - 1), h = reps.map { $0.pixelsHigh }.max()!
let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
var x = 0
for r in reps { r.draw(in: NSRect(x: x, y: 0, width: r.pixelsWide, height: r.pixelsHigh)); x += r.pixelsWide + 8 }
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments.last!))
