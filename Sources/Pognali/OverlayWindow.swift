import AppKit

extension NSWindow {
    func configureAsAssistantOverlay(level: Level) {
        self.level = level
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
    }
}

final class AssistantPanel: CaptureProtectedPanel {
    var dismissDisclosure: () -> Bool = { false }
    private var layoutSize: NSSize?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func zoom(_ sender: Any?) {}
    override func toggleFullScreen(_ sender: Any?) {}
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.19 }

    func applyLayoutFrame(_ target: NSRect, animate: Bool) {
        // AppKit may set intermediate frames during the disclosure animation.
        layoutSize = nil
        defer { layoutSize = frame.size }
        if abs(frame.height - target.height) > 0.5 || abs(frame.width - target.width) > 0.5 {
            super.setFrame(target, display: true, animate: animate)
        }
    }

    // AppKit can request a different size even without the resizable style mask.
    override func setFrame(_ frameRect: NSRect, display shouldDisplay: Bool) {
        guard layoutSize == nil || frameRect.size == layoutSize else { return }
        super.setFrame(frameRect, display: shouldDisplay)
    }

    override func setFrame(_ frameRect: NSRect, display shouldDisplay: Bool, animate shouldAnimate: Bool) {
        guard layoutSize == nil || frameRect.size == layoutSize else { return }
        super.setFrame(frameRect, display: shouldDisplay, animate: shouldAnimate)
    }

    override func cancelOperation(_ sender: Any?) {
        if !dismissDisclosure() { super.cancelOperation(sender) }
    }
}
