import AppKit

extension NSWindow {
    func configureAsAssistantOverlay(level: Level) {
        self.level = level
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
    }
}

final class AssistantPanel: NSPanel {
    var dismissDisclosure: () -> Bool = { false }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func zoom(_ sender: Any?) {}
    override func toggleFullScreen(_ sender: Any?) {}
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.19 }
    override func cancelOperation(_ sender: Any?) {
        if !dismissDisclosure() { super.cancelOperation(sender) }
    }
}
