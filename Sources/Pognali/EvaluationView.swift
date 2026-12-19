import AppKit
import ChessCore

struct PositionEvaluation: Equatable {
    let title: String
    let value: String
    let whiteShare: CGFloat

    init(_ score: EngineOutput.Score, turn: Side) {
        let sign = turn == .white ? 1 : -1
        switch score {
        case .centipawns(let cp):
            let advantage = cp * sign
            let side = advantage > 0 ? "White" : "Black"
            switch advantage.magnitude {
            case 0..<20: title = "Equal position"
            case 20..<80: title = "\(side) slightly better"
            case 80..<250: title = "\(side) better"
            default: title = "\(side) winning"
            }
            value = cp == 0 ? "0,00" : score.display(for: turn)
            // Compress large advantages while keeping small changes near the center visible.
            whiteShare = 0.5 + 0.48 * tanh(CGFloat(advantage) / 300)
        case .mate(let moves):
            let white = (moves >= 0) == (sign == 1)
            title = white ? "White mates in \(moves.magnitude)" : "Black mates in \(moves.magnitude)"
            value = score.display(for: turn)
            whiteShare = white ? 1 : 0
        }
    }
}

final class EvaluationView: NSView {
    static let height: CGFloat = 87
    private var score: PositionEvaluation?
    private var title = ""
    private var displayedShare: CGFloat = 0.5
    private var animation: Task<Void, Never>?

    private func moveBar(to target: CGFloat, animated: Bool) {
        animation?.cancel()
        guard animated, window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              abs(target - displayedShare) * bounds.width > 1 else {
            displayedShare = target
            return
        }
        // Retarget from the visible boundary when a deeper search changes the score.
        let start = displayedShare
        let began = CACurrentMediaTime()
        animation = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let progress = min(1, (CACurrentMediaTime() - began) / 0.15)
                let remaining = 1 - progress
                displayedShare = target + (start - target) * remaining * remaining
                needsDisplay = true
                if progress >= 1 { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func update(_ score: PositionEvaluation?, pending: Bool) {
        let title = score.map { pending ? "Last evaluation" : $0.title } ?? "Evaluating…"
        guard self.score != score || self.title != title else { return }
        if score?.whiteShare != self.score?.whiteShare {
            moveBar(to: score?.whiteShare ?? 0.5, animated: self.score != nil && score != nil)
        }
        self.score = score
        self.title = title
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("\(title), \(score?.value ?? "—")")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let ink = NSColor(white: 0.14, alpha: 1)
        let share = score?.whiteShare ?? 0.5
        let dot = NSBezierPath(ovalIn: NSRect(x: 16, y: 50, width: 16, height: 16))
        (share > 0.5 ? NSColor.white : share < 0.5 ? ink : .lightGray).setFill()
        dot.fill()
        NSColor.lightGray.setStroke()
        dot.stroke()
        let number = NSAttributedString(string: score?.value ?? "—", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 27, weight: .bold), .foregroundColor: ink
        ])
        let x = bounds.width - 16 - number.size().width
        number.draw(at: NSPoint(x: x, y: 58 - number.size().height / 2))
        let label = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: ink
        ])
        label.draw(in: NSRect(x: 41, y: 58 - label.size().height / 2, width: x - 45, height: label.size().height))

        let bar = NSRect(x: 16, y: 18, width: bounds.width - 32, height: 12)
        let shape = NSBezierPath(roundedRect: bar, xRadius: 6, yRadius: 6)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSColor.white.setFill()
        bar.fill()
        ink.setFill()
        bar.divided(atDistance: bar.width * displayedShare, from: .minXEdge).remainder.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.2).setStroke()
        shape.stroke()
        let marker = NSRect(x: bar.midX - 1, y: bar.minY - 3, width: 2, height: 18)
        NSColor.white.withAlphaComponent(0.7).setFill()
        marker.insetBy(dx: -1, dy: 0).fill()
        NSColor.black.setFill()
        marker.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
