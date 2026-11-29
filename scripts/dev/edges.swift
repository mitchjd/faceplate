// Usage: swift edges.swift <window.png>. Reads a window capture taken with its alpha (shot.sh alpha mode).
import AppKit
// Max and mean alpha (0-255) in the outermost 3-pixel band of each window edge. Glow there is glow the edge cuts off.
let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
let w = rep.pixelsWide, h = rep.pixelsHigh
func alpha(_ x: Int, _ y: Int) -> Int { Int((rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) * 255) }
func band(_ points: [(Int, Int)]) -> String {
    let a = points.map { alpha($0.0, $0.1) }
    return "max \(a.max()!) mean \(a.reduce(0, +) / a.count)"
}
let inset = h / 10   // skip the rounded corners
print("bottom:", band((inset..<w - inset).flatMap { x in (h - 3..<h).map { (x, $0) } }))
print("top:   ", band((inset..<w - inset).flatMap { x in (0..<3).map { (x, $0) } }))
print("left:  ", band((inset..<h - inset).flatMap { y in (0..<3).map { ($0, y) } }))
print("right: ", band((inset..<h - inset).flatMap { y in (w - 3..<w).map { ($0, y) } }))
