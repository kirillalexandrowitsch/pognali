import AppKit

final class BoardArrowPanel: BoardHintPanel {
    private let canvas = BoardArrowView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))

    init() {
        super.init(canvas: canvas)
    }

    func show(from origin: NSRect, to destination: NSRect, scale: CGFloat) {
        let windowRect = origin.union(destination).integral
        let start = NSPoint(x: origin.midX - windowRect.minX, y: origin.midY - windowRect.minY)
        let end = NSPoint(x: destination.midX - windowRect.minX, y: destination.midY - windowRect.minY)
        let cellSize = min(origin.width, origin.height, destination.width, destination.height)
        guard let path = Self.path(from: start, to: end, cellSize: cellSize, scale: scale)
        else { hide(); return }
        if frame != windowRect { setFrame(windowRect, display: false) }
        canvas.arrow = path
        reveal()
    }

    static func path(from start: NSPoint, to end: NSPoint, cellSize: CGFloat, scale: CGFloat) -> NSBezierPath? {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return nil }
        let direction = CGVector(dx: dx / length, dy: dy / length)
        let perpendicular = CGVector(dx: -direction.dy, dy: direction.dx)

        func halfWidth(_ width: CGFloat) -> CGFloat {
            let center: CGFloat
            if dx == 0 { center = start.x }
            else if dy == 0 { center = start.y }
            else { return width }
            // Keep both edges of an axis-aligned shaft on physical pixels.
            return center - ((center - width) * scale).rounded(.down) / scale
        }

        func offset(_ point: NSPoint, by distance: CGFloat) -> NSPoint {
            NSPoint(x: point.x + perpendicular.dx * distance, y: point.y + perpendicular.dy * distance)
        }

        let shaft = halfWidth(cellSize * 0.055)
        let head = halfWidth(cellSize * 0.16)
        let headLength = min(cellSize * 0.28, length / 2)
        let neck = NSPoint(x: end.x - direction.dx * headLength, y: end.y - direction.dy * headLength)
        let path = NSBezierPath()
        path.move(to: offset(start, by: shaft))
        path.line(to: offset(neck, by: shaft))
        path.line(to: offset(neck, by: head))
        path.line(to: end)
        path.line(to: offset(neck, by: -head))
        path.line(to: offset(neck, by: -shaft))
        path.line(to: offset(start, by: -shaft))
        path.close()
        return path
    }
}

private final class BoardArrowView: NSView {
    var arrow: NSBezierPath? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        BoardHintPanel.hintColor.setFill()
        arrow?.fill()
    }
}
