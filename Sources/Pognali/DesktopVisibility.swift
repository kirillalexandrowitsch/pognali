import AppKit

struct DesktopWindow: Equatable, Sendable {
    struct Identity: Equatable {
        let id: CGWindowID
        let owner: pid_t
    }

    let id: CGWindowID
    let owner: pid_t
    let bounds: CGRect

    var identity: Identity { Identity(id: id, owner: owner) }
}

struct DesktopVisibility: Sendable {
    let windows: [DesktopWindow]
    let foreground: pid_t?
    let assistant: pid_t

    @MainActor
    static func current() -> DesktopVisibility {
        let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [[String: Any]] ?? []
        let normalLayer = CGWindowLevelForKey(.normalWindow)
        let floatingLayer = CGWindowLevelForKey(.floatingWindow)
        let windows = visible.compactMap { record -> DesktopWindow? in
            guard let id = record[kCGWindowNumber as String] as? NSNumber,
                  let owner = record[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = record[kCGWindowLayer as String] as? Int32,
                  (normalLayer...floatingLayer).contains(layer),
                  let alpha = record[kCGWindowAlpha as String] as? Double, alpha > 0.05,
                  let bounds = record[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  !rect.isEmpty else { return nil }
            return DesktopWindow(id: id.uint32Value, owner: owner.int32Value, bounds: rect)
        }
        return DesktopVisibility(windows: windows, foreground: foregroundProcess,
                                 assistant: ProcessInfo.processInfo.processIdentifier)
    }

    @MainActor
    static var foregroundProcess: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    func isForeground(_ owner: pid_t) -> Bool {
        foreground == owner || foreground == assistant
    }

    func hasPossibleSource(on display: CGRect) -> Bool {
        windows.contains { $0.owner != assistant && isForeground($0.owner) && $0.bounds.intersects(display) }
    }

    func visibleWindow(id: CGWindowID) -> DesktopWindow? {
        windows.first { $0.id == id && $0.owner != assistant && isForeground($0.owner) }
    }

    /// The window list is front to back. An unrelated window covering the board
    /// invalidates the association even when ScreenCaptureKit still streams it.
    func visibleWindow(containing board: CGRect, matching id: CGWindowID? = nil) -> DesktopWindow? {
        let interior = board.insetBy(dx: 2, dy: 2)
        guard !interior.isEmpty,
              let window = windows.first(where: { $0.owner != assistant && $0.bounds.intersects(interior) }),
              window.bounds.contains(interior), isForeground(window.owner),
              id == nil || window.id == id else { return nil }
        return window
    }
}
