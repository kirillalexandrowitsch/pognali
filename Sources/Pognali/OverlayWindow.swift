import AppKit

extension NSWindow {
    func configureAsAssistantOverlay(level: Level) {
        self.level = level
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
    }
}

final class AssistantPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.19 }
}
