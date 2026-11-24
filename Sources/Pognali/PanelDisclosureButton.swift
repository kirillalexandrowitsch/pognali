import AppKit
import QuartzCore

final class PanelDisclosureButton: PanelButton {
    private let chevron = CAShapeLayer()
    private var expanded = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        setButtonType(.pushOnPushOff)
        wantsLayer = true

        let path = CGMutablePath()
        path.move(to: CGPoint(x: 2, y: 3))
        path.addLine(to: CGPoint(x: 7, y: 8))
        path.addLine(to: CGPoint(x: 12, y: 3))
        chevron.path = path
        chevron.bounds = CGRect(x: 0, y: 0, width: 14, height: 12)
        chevron.strokeColor = NSColor.black.cgColor
        chevron.fillColor = nil
        chevron.lineWidth = 1.65
        chevron.lineCap = .round
        chevron.lineJoin = .round
        layer?.addSublayer(chevron)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chevron.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        state = expanded ? .on : .off
        setAccessibilityHelp(expanded ? "Свернуть настройки" : "Раскрыть настройки")
        guard self.expanded != expanded else { return }
        let previousAngle = (chevron.presentation()?.value(forKeyPath: "transform.rotation.z") as? NSNumber)?
            .doubleValue ?? (self.expanded ? Double.pi : 0)
        self.expanded = expanded

        let angle = expanded ? Double.pi : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chevron.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        CATransaction.commit()

        chevron.removeAnimation(forKey: "disclosure")
        if animated {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = previousAngle
            spin.toValue = angle
            spin.duration = 0.19
            spin.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            chevron.add(spin, forKey: "disclosure")
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shade: CGFloat = isHighlighted ? 0.88 : (hovered || expanded) ? 0.92 : 0.96
        NSColor(white: shade, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8).fill()
    }
}
