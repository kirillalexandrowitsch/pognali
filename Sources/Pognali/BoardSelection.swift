import AppKit
import SwiftUI

@MainActor
final class BoardSelection {
    private let window: SelectionWindow
    private let canvas: SelectionCanvas
    private let state = SelectionState()

    init?(screen: NSScreen, initial: ScreenRegion?, finish: @escaping (ScreenRegion?) -> Void) {
        guard let id = screen.displayID else { return nil }
        let size = screen.frame.size
        canvas = SelectionCanvas(frame: NSRect(origin: .zero, size: size))
        window = SelectionWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false, screen: screen)
        window.setFrame(screen.frame, display: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.level = .popUpMenu
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = canvas

        if let initial, initial.displayID == id {
            canvas.selection = screen.rect(for: initial)
                .offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        }
        let abort = { [weak window] in
            window?.orderOut(nil)
            finish(nil)
        }
        let confirm = { [weak window, weak canvas] in
            guard let box = canvas?.selection, box.width >= 180, box.height >= 180 else { return }
            let normalized = CGRect(x: box.minX / size.width, y: (size.height - box.maxY) / size.height,
                                    width: box.width / size.width, height: box.height / size.height)
            window?.orderOut(nil)
            finish(ScreenRegion(displayID: id, normalized: normalized))
        }
        window.cancelSelection = abort
        canvas.onChange = { [weak state] box in
            let canConfirm = (box?.width ?? 0) >= 180 && (box?.height ?? 0) >= 180
            if let state, state.canConfirm != canConfirm { state.canConfirm = canConfirm }
        }
        canvas.onChange(canvas.selection)

        let title = NSScreen.screens.firstIndex { $0.displayID == id }.map { "Display \($0 + 1)" } ?? ""
        let controls = SelectionHostingView(rootView: SelectionControls(state: state, display: title,
                                                                  abort: abort, confirm: confirm))
        controls.frame = NSRect(x: max(10, size.width - 371), y: max(10, size.height - 185),
                                width: 350, height: 153)
        controls.autoresizingMask = [.minXMargin, .minYMargin]
        canvas.addSubview(controls)
        window.excludeFromScreenCapture()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    func close() { window.orderOut(nil) }
}

@MainActor
private final class SelectionState: ObservableObject {
    @Published var canConfirm = false
}

private struct SelectionControls: View {
    @ObservedObject var state: SelectionState
    let display: String
    let abort: () -> Void
    let confirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Select the board area").font(.system(size: 17, weight: .semibold))
            Text(display).font(.caption).foregroundStyle(.secondary)
            Text("Select all 64 squares.").font(.system(size: 13))
            Divider()
            HStack(spacing: 10) {
                Button("Cancel", action: abort).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Confirm", action: confirm).keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).tint(.black)
                    .disabled(!state.canConfirm)
            }
        }
        .padding(15)
        .frame(width: 350)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
    }
}

private final class SelectionHostingView: NSHostingView<SelectionControls> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class SelectionWindow: CaptureProtectedPanel {
    var cancelSelection: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { cancelSelection() }
}

private final class SelectionCanvas: NSView {
    var selection: NSRect? {
        didSet {
            guard oldValue != selection else { return }
            let oldArea = oldValue?.insetBy(dx: -6, dy: -6) ?? .null
            let newArea = selection?.insetBy(dx: -6, dy: -6) ?? .null
            setNeedsDisplay(oldArea.union(newArea).intersection(bounds))
            onChange(selection)
        }
    }
    var onChange: (NSRect?) -> Void = { _ in }
    private var anchor: NSPoint?
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        dim.windingRule = .evenOdd
        if let selection { dim.appendRect(selection) }
        NSColor.black.withAlphaComponent(0.42).setFill()
        dim.fill()

        guard let selection, selection.width > 0 else { return }
        let border = NSBezierPath(rect: selection)
        NSColor.black.setStroke()
        border.lineWidth = 4
        border.stroke()
        NSColor.white.setStroke()
        border.lineWidth = 2
        border.stroke()
        for corner in corners(selection) {
            let handle = NSBezierPath(rect: NSRect(x: corner.x - 4, y: corner.y - 4, width: 8, height: 8))
            NSColor.white.setFill()
            handle.fill()
            NSColor.black.setStroke()
            handle.lineWidth = 1
            handle.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let selection {
            let corners = corners(selection)
            if let index = corners.firstIndex(where: { hypot($0.x - point.x, $0.y - point.y) < 14 }) {
                anchor = corners[3 - index]
                return
            }
        }
        anchor = point
        selection = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        let point = convert(event.locationInWindow, from: nil)
        let xSign: CGFloat = point.x >= anchor.x ? 1 : -1
        let ySign: CGFloat = point.y >= anchor.y ? 1 : -1
        let freeX = xSign > 0 ? bounds.maxX - anchor.x : anchor.x - bounds.minX
        let freeY = ySign > 0 ? bounds.maxY - anchor.y : anchor.y - bounds.minY
        let size = max(0, min(max(abs(point.x - anchor.x), abs(point.y - anchor.y)), freeX, freeY))
        let end = NSPoint(x: anchor.x + xSign * size, y: anchor.y + ySign * size)
        selection = NSRect(x: min(anchor.x, end.x), y: min(anchor.y, end.y), width: size, height: size)
    }

    override func mouseUp(with event: NSEvent) { anchor = nil }

    private func corners(_ rect: NSRect) -> [NSPoint] {
        [NSPoint(x: rect.minX, y: rect.minY), NSPoint(x: rect.minX, y: rect.maxY),
         NSPoint(x: rect.maxX, y: rect.minY), NSPoint(x: rect.maxX, y: rect.maxY)]
    }
}
