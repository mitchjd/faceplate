import AppKit

/// Drawn over the deck while the user adjusts its size. The deck is mostly transparent, and clicks pass through
/// clear pixels, so its edges are hard to find. This fills the window faintly so every edge and corner can be
/// grabbed, outlines it, and shows the size and grid with a Done button.
final class ResizeOverlay: NSView {
    private let readout = NSTextField(labelWithString: "")
    private let done: NSButton

    init(onDone: @escaping () -> Void) {
        done = ClosureButton(title: "Done", action: onDone)
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        readout.textColor = .white
        readout.alignment = .center
        done.bezelStyle = .rounded
        done.controlSize = .small
        let stack = NSStackView(views: [readout, done])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: centerXAnchor),
                                     stack.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(width: Double, height: Double, bands: Int, rows: Int) {
        readout.stringValue = "\(Int(width.rounded())) × \(Int(height.rounded())) pt\n\(bands) × \(rows) segments"
    }

    /// Dragging the middle moves the deck, as it does without the overlay.
    override var mouseDownCanMoveWindow: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 1.5, dy: 1.5)
        let outline = NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.35).setFill()
        outline.fill()
        NSColor.white.withAlphaComponent(0.8).setStroke()
        outline.lineWidth = 1.5
        outline.setLineDash([6, 4], count: 2, phase: 0)
        outline.stroke()

        // Handles at the corners and edge midpoints show where to drag.
        NSColor.white.setFill()
        let s = 8.0
        for x in [box.minX, box.midX, box.maxX] {
            for y in [box.minY, box.midY, box.maxY] where !(x == box.midX && y == box.midY) {
                NSBezierPath(roundedRect: NSRect(x: x - s / 2, y: y - s / 2, width: s, height: s), xRadius: 2, yRadius: 2).fill()
            }
        }
    }
}

private final class ClosureButton: NSButton {
    private let run: () -> Void

    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(frame: .zero)
        self.title = title
        target = self
        self.action = #selector(fire)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}
