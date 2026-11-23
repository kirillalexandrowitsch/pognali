import AppKit
import ChessCore

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func forDisplay(_ id: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == id }
    }

    func rect(for region: ScreenRegion) -> NSRect {
        let box = region.normalized
        return NSRect(x: frame.minX + box.minX * frame.width,
                      y: frame.minY + (1 - box.maxY) * frame.height,
                      width: box.width * frame.width,
                      height: box.height * frame.height)
    }
}

@MainActor
final class BoardOverlay {
    private let window: NSWindow
    private let view: HighlightView

    init() {
        view = HighlightView()
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = view
    }

    func show(_ move: Move, bottom: Side, region: ScreenRegion) {
        guard let screen = NSScreen.forDisplay(region.displayID) else { hide(); return }
        let frame = screen.rect(for: region)
        if window.frame != frame { window.setFrame(frame, display: true) }
        view.update(move: move, bottom: bottom)
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() {
        if window.isVisible { window.orderOut(nil) }
    }
}

private final class HighlightView: NSView {
    private var move: Move?
    private var bottom = Side.white

    func update(move: Move, bottom: Side) {
        guard self.move != move || self.bottom != bottom else { return }
        self.move = move
        self.bottom = bottom
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let move else { return }
        let geometry = BoardGeometry(rect: bounds)

        func mark(_ square: Square, opacity: CGFloat) {
            let cell = geometry.cell(square: square, bottom: bottom)
            let rect = NSRect(x: cell.minX, y: bounds.maxY - cell.maxY,
                              width: cell.width, height: cell.height).insetBy(dx: 2, dy: 2)
            let path = NSBezierPath(rect: rect)
            NSColor.black.withAlphaComponent(opacity).setFill()
            path.fill()
            NSColor.black.setStroke()
            path.lineWidth = min(4, max(2, cell.width * 0.045))
            path.stroke()
        }

        mark(move.from, opacity: 0.09)
        mark(move.to, opacity: 0.36)
    }
}
