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
    private struct Presentation: Equatable {
        let move: Move
        let bottom: Side
        let region: ScreenRegion
        let screenFrame: NSRect
        let scale: CGFloat
        let style: BoardHintStyle
    }

    private let origin = BoardSquarePanel(tint: 0.12)
    private let destination = BoardSquarePanel(tint: 0)
    private let arrow = BoardArrowPanel()
    private var lastPresentation: Presentation?

    func show(_ move: Move, bottom: Side, region: ScreenRegion, style: BoardHintStyle) {
        guard let screen = NSScreen.forDisplay(region.displayID) else { hide(); return }
        let scale = screen.backingScaleFactor
        let presentation = Presentation(move: move, bottom: bottom, region: region, screenFrame: screen.frame,
                                        scale: scale, style: style)
        let windows: [BoardHintPanel] = style == .squares ? [origin, destination] : [arrow]
        if lastPresentation == presentation, windows.allSatisfy(\.isPresented) { return }
        let board = screen.convertRectToBacking(screen.rect(for: region))
        let margin = style == .squares
            ? screen.convertRectToBacking(NSRect(origin: .zero, size: region.coverageMargin)).size : .zero
        let frames = Self.frames(for: move, bottom: bottom, boardInBacking: board, marginInBacking: margin)
        let originRect = screen.convertRectFromBacking(frames.origin)
        let destinationRect = screen.convertRectFromBacking(frames.destination)
        guard min(originRect.width, originRect.height, destinationRect.width, destinationRect.height) >= 8
        else { hide(); return }
        switch style {
        case .squares:
            arrow.hide()
            origin.show(in: originRect)
            destination.show(in: destinationRect)
        case .arrows:
            origin.hide()
            destination.hide()
            arrow.show(move, from: originRect, to: destinationRect, scale: scale)
        }
        lastPresentation = presentation
    }

    func hide() {
        lastPresentation = nil
        origin.hide()
        destination.hide()
        arrow.hide()
    }

    static func frames(for move: Move, bottom: Side, boardInBacking board: NSRect, marginInBacking margin: CGSize = .zero)
        -> (origin: NSRect, destination: NSRect) {
        let geometry = BoardGeometry(rect: NSRect(x: 0, y: 0, width: 1, height: 1))

        func frame(for square: Square) -> NSRect {
            let cell = geometry.cell(square: square, bottom: bottom)
            // Snap shared grid lines to backing pixels before measuring the cell.
            let left = (board.minX + cell.minX * board.width).rounded()
            let right = (board.minX + cell.maxX * board.width).rounded()
            let bottom = (board.maxY - cell.maxY * board.height).rounded()
            let top = (board.maxY - cell.minY * board.height).rounded()
            return NSRect(x: left, y: bottom, width: right - left, height: top - bottom)
                .insetBy(dx: -margin.width.rounded(.up), dy: -margin.height.rounded(.up))
        }

        return (frame(for: move.from), frame(for: move.to))
    }
}

class BoardHintPanel: CaptureProtectedPanel {
    static let hintColor = NSColor.black
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    var isPresented: Bool { isVisible && isOnActiveSpace }

    init(canvas: NSView) {
        super.init(contentRect: canvas.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        configureAsAssistantOverlay(level: .statusBar)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = canvas
        excludeFromScreenCapture()
    }

    func reveal() {
        if !isPresented { orderFrontRegardless() }
    }

    func hide() {
        if isVisible { orderOut(nil) }
    }
}

final class BoardSquarePanel: BoardHintPanel {
    private let outline = CALayer()

    init(tint: CGFloat) {
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        canvas.wantsLayer = true
        outline.frame = canvas.bounds
        outline.backgroundColor = Self.hintColor.withAlphaComponent(tint).cgColor
        outline.borderColor = Self.hintColor.cgColor
        outline.borderWidth = 3
        canvas.layer?.addSublayer(outline)
        super.init(canvas: canvas)
    }

    func show(in rect: NSRect) {
        setOutlineFrame(rect)
        reveal()
    }

    func setOutlineFrame(_ rect: NSRect) {
        // AppKit rounds the window to whole points. Draw inside it at the exact backing pixel offset.
        let windowRect = rect.integral
        let localRect = rect.offsetBy(dx: -windowRect.minX, dy: -windowRect.minY)
        guard frame != windowRect || outline.frame != localRect else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if frame != windowRect { setFrame(windowRect, display: false) }
        outline.frame = localRect
        CATransaction.commit()
    }
}
