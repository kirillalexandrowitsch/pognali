import AppKit
import ChessCore

final class BoardArrowPanel: BoardHintPanel {
    private let canvas = BoardArrowView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))

    init() {
        super.init(canvas: canvas)
        canvas.wantsLayer = true
    }

    func show(_ move: Move, from origin: NSRect, to destination: NSRect, scale: CGFloat) {
        let windowRect = origin.union(destination).integral
        let start = NSPoint(x: origin.midX - windowRect.minX, y: origin.midY - windowRect.minY)
        let end = NSPoint(x: destination.midX - windowRect.minX, y: destination.midY - windowRect.minY)
        let cellSize = min(origin.width, origin.height, destination.width, destination.height)
        guard let path = Self.path(for: move, from: start, to: end, cellSize: cellSize, scale: scale)
        else { hide(); return }
        if frame != windowRect { setFrame(windowRect, display: false) }
        canvas.arrow = path
        canvas.fadeIn()
        reveal()
    }

    static func path(for move: Move, from start: NSPoint, to end: NSPoint, cellSize: CGFloat, scale: CGFloat)
        -> NSBezierPath? {
        guard start != end else { return nil }
        let files = abs(move.to.file - move.from.file)
        let ranks = abs(move.to.rank - move.from.rank)
        let corner: NSPoint?
        switch (files, ranks) {
        case (1, 2): corner = NSPoint(x: start.x, y: end.y)
        case (2, 1): corner = NSPoint(x: end.x, y: start.y)
        default: corner = nil
        }

        func direction(from first: NSPoint, to last: NSPoint) -> CGVector {
            let dx = last.x - first.x
            let dy = last.y - first.y
            let length = hypot(dx, dy)
            return CGVector(dx: dx / length, dy: dy / length)
        }

        func halfWidth(_ width: CGFloat, at point: NSPoint, along direction: CGVector) -> CGFloat {
            let center: CGFloat
            if direction.dx == 0 { center = point.x }
            else if direction.dy == 0 { center = point.y }
            else { return width }
            // Keep both edges of an axis-aligned section on physical pixels.
            return center - ((center - width) * scale).rounded() / scale
        }

        func side(_ point: NSPoint, along direction: CGVector, by distance: CGFloat) -> NSPoint {
            NSPoint(x: point.x - direction.dy * distance, y: point.y + direction.dx * distance)
        }

        let first = direction(from: start, to: corner ?? end)
        let last = direction(from: corner ?? start, to: end)
        let shaftHalfWidth = cellSize * 0.11
        let firstWidth = halfWidth(shaftHalfWidth, at: start, along: first)
        let lastWidth = halfWidth(shaftHalfWidth, at: end, along: last)
        let headWidth = halfWidth(cellSize * 0.26, at: end, along: last)
        // Start near the edge of the origin square so the shaft clears the piece.
        let tailOffset = cellSize * 0.36
        let headLength = cellSize * 0.36
        let tail = NSPoint(x: start.x + first.dx * tailOffset, y: start.y + first.dy * tailOffset)
        let neck = NSPoint(x: end.x - last.dx * headLength, y: end.y - last.dy * headLength)
        let path = NSBezierPath()
        path.move(to: side(tail, along: first, by: firstWidth))
        if let corner {
            // Offset along both normals to join the two legs as a single filled shape.
            path.line(to: side(side(corner, along: first, by: firstWidth), along: last, by: lastWidth))
        }
        path.line(to: side(neck, along: last, by: lastWidth))
        path.line(to: side(neck, along: last, by: headWidth))
        path.line(to: end)
        path.line(to: side(neck, along: last, by: -headWidth))
        path.line(to: side(neck, along: last, by: -lastWidth))
        if let corner {
            path.line(to: side(side(corner, along: first, by: -firstWidth), along: last, by: -lastWidth))
        }
        path.line(to: side(tail, along: first, by: -firstWidth))
        path.close()
        return path
    }
}

private final class BoardArrowView: NSView {
    private static let fillColor = NSColor(srgbRed: 0.92, green: 0.45, blue: 0.23, alpha: 0.72)

    var arrow: NSBezierPath? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        Self.fillColor.setFill()
        arrow?.fill()
    }

    func fadeIn() {
        layer?.removeAnimation(forKey: "hintFade")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.25
        fade.toValue = 1
        fade.duration = 0.16
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer?.add(fade, forKey: "hintFade")
    }
}
