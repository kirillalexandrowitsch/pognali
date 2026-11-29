import AppKit

final class PanelLevelButton: PanelButton {
    private let caption = NSAttributedString(string: "Level", attributes: [
        .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor
    ])
    private var levelTitle = NSAttributedString(string: "")
    private var expanded = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        setButtonType(.pushOnPushOff)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: 104, height: 34) }

    func update(level: PlayLevel, expanded: Bool) {
        guard title != level.title || self.expanded != expanded else { return }
        title = level.title
        self.expanded = expanded
        state = expanded ? .on : .off
        setAccessibilityLabel("Skill level, \(title)")
        setAccessibilityHelp(expanded ? "Collapse the skill level list" : "Expand the skill level list")
        levelTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.black
        ])
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        let shade: CGFloat = isHighlighted ? 0.88 : (hovered || expanded) ? 0.92 : 0.96
        NSColor(white: shade, alpha: 1).setFill()
        shape.fill()
        if expanded {
            NSColor(white: 0.80, alpha: 1).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }

        caption.draw(at: NSPoint(x: 10, y: bounds.midY - caption.size().height))
        levelTitle.draw(at: NSPoint(x: 10, y: bounds.midY))
        drawIcon(expanded ? "chevron.up" : "chevron.down", size: 9,
                 center: NSPoint(x: bounds.maxX - 13, y: bounds.midY), color: .black)
    }
}

final class PanelLevelOption: PanelButton {
    let level: PlayLevel

    init(level: PlayLevel) {
        self.level = level
        super.init(frame: .zero)
        title = level.title
        identifier = NSUserInterfaceItemIdentifier("level-\(level.rawValue)")
        isBordered = false
        setButtonType(.pushOnPushOff)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        let shade: CGFloat = selected ? 0.13 : isHighlighted ? 0.88 : hovered ? 0.93 : 0.975
        NSColor(white: shade, alpha: 1).setFill()
        shape.fill()
        if !selected {
            NSColor(white: 0.91, alpha: 1).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }

        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: selected ? NSColor.white : NSColor.black
        ])
        let size = text.size()
        let x = bounds.midX - size.width / 2 + (selected ? 6 : 0)
        text.draw(at: NSPoint(x: x, y: bounds.midY - size.height / 2))
        if selected {
            drawIcon("checkmark", size: 8, center: NSPoint(x: x - 8, y: bounds.midY), color: .white)
        }
    }
}

private extension PanelButton {
    func drawIcon(_ name: String, size: CGFloat, center: NSPoint, color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        image.draw(in: NSRect(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2,
                              width: image.size.width, height: image.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
