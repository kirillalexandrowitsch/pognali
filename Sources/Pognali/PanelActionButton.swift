import AppKit

final class PanelActionButton: PanelButton {
    var symbol: String? {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }
    var primary = false {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        setButtonType(.momentaryChange)
        font = .systemFont(ofSize: 13, weight: .medium)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        let inset = primary ? 16.0 : 55.0
        return NSSize(width: ceil((title as NSString).size(withAttributes: titleAttributes).width + inset),
                      height: primary ? 30 : 33)
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        let shade: CGFloat = primary ? (isHighlighted ? 0.24 : hovered ? 0.14 : 0.08)
                                     : (isHighlighted ? 0.88 : hovered ? 0.92 : 0.965)
        NSColor(white: shade, alpha: 1).setFill()
        card.fill()
        if !primary {
            NSColor(white: 0.91, alpha: 1).setStroke()
            card.lineWidth = 1
            card.stroke()
        }

        let string = title as NSString
        let size = string.size(withAttributes: titleAttributes)
        let x = primary ? (bounds.width - size.width) / 2 : 33
        string.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2), withAttributes: titleAttributes)

        if let symbol { drawSymbol(symbol, x: 10, size: 14, color: .black) }
        if !primary { drawSymbol("chevron.right", x: bounds.width - 19, size: 9, color: .secondaryLabelColor) }
    }

    private var titleAttributes: [NSAttributedString.Key: Any] {
        [.font: font ?? NSFont.systemFont(ofSize: 13),
         .foregroundColor: primary ? NSColor.white : NSColor.black]
    }

    private func drawSymbol(_ name: String, x: CGFloat, size: CGFloat, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        image.draw(in: NSRect(x: x, y: (bounds.height - image.size.height) / 2,
                              width: image.size.width, height: image.size.height))
    }
}
