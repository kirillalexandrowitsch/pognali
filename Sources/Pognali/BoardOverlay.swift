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
    private let origin = BoardSquarePanel(tint: 0.12)
    private let destination = BoardSquarePanel(tint: 0.42)

    func show(_ move: Move, bottom: Side, region: ScreenRegion) {
        guard let screen = NSScreen.forDisplay(region.displayID) else { hide(); return }
        let frames = Self.frames(for: move, bottom: bottom, board: screen.rect(for: region))
        guard frames.origin.width >= 4, frames.destination.height >= 4 else { hide(); return }
        origin.show(in: frames.origin)
        destination.show(in: frames.destination)
    }

    func hide() {
        if origin.isVisible { origin.orderOut(nil) }
        if destination.isVisible { destination.orderOut(nil) }
    }

    static func frames(for move: Move, bottom: Side, board: NSRect) -> (origin: NSRect, destination: NSRect) {
        let geometry = BoardGeometry(rect: NSRect(origin: .zero, size: board.size))

        func frame(for square: Square) -> NSRect {
            let cell = geometry.cell(square: square, bottom: bottom)
            return NSRect(x: board.minX + cell.minX, y: board.maxY - cell.maxY,
                          width: cell.width, height: cell.height).insetBy(dx: 2, dy: 2)
        }

        return (frame(for: move.from), frame(for: move.to))
    }
}

final class BoardSquarePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(tint: CGFloat) {
        let initialFrame = NSRect(x: 0, y: 0, width: 8, height: 8)
        super.init(contentRect: initialFrame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        configureAsAssistantOverlay(level: .statusBar)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none

        let square = NSView(frame: initialFrame)
        square.wantsLayer = true
        square.layer?.backgroundColor = NSColor.black.withAlphaComponent(tint).cgColor
        square.layer?.borderColor = NSColor.black.cgColor
        square.layer?.borderWidth = 3
        contentView = square
    }

    func show(in rect: NSRect) {
        if frame != rect {
            setFrame(rect, display: true)
            contentView?.layer?.borderWidth = min(4, max(2, rect.width * 0.045))
        }
        if !isVisible || !isOnActiveSpace { orderFrontRegardless() }
    }
}
