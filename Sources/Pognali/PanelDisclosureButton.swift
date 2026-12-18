import AppKit

final class PanelDisclosureButton: PanelButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        setButtonType(.pushOnPushOff)
    }

    required init?(coder: NSCoder) { nil }

    func setExpanded(_ expanded: Bool) {
        state = expanded ? .on : .off
        setAccessibilityHelp(expanded ? "Collapse settings" : "Expand settings")
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovered || isHighlighted || state == .on {
            NSColor(white: isHighlighted ? 0.88 : 0.92, alpha: 1).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8).fill()
        }
        drawIcon("slider.horizontal.3", size: 15, center: NSPoint(x: bounds.midX, y: bounds.midY), color: .black)
    }
}
