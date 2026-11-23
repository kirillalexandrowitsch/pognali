import AppKit
import Combine
import SwiftUI

@MainActor
final class PognaliDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = PanelModel()
    private var controller: PanelController?
    private var analysis: AnalysisCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let applicationItem = NSMenuItem()
        mainMenu.addItem(applicationItem)
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "Quit Pognali",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        NSApp.mainMenu = mainMenu

        let controller = PanelController(model: model)
        controller.panel.delegate = self
        controller.show()
        self.controller = controller
        let analysis = AnalysisCoordinator(model: model, panel: controller)
        self.analysis = analysis
        analysis.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        analysis?.close()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class PanelController {
    let panel: NSPanel
    private let model: PanelModel
    private let content: NSHostingView<PanelView>
    private var subscriptions = Set<AnyCancellable>()

    init(model: PanelModel) {
        self.model = model
        content = NSHostingView(rootView: PanelView(model: model))
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 350, height: 114),
                        styleMask: [.titled, .closable, .miniaturizable, .utilityWindow],
                        backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.backgroundColor = .white
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = content
        panel.title = model.displayName

        let pin = NSButton(image: NSImage(systemSymbolName: "pin.fill",
                                           accessibilityDescription: "Above other windows") ?? NSImage(),
                           target: self, action: #selector(togglePin))
        pin.isBordered = false
        pin.setFrameSize(NSSize(width: 24, height: 22))
        pin.toolTip = "Keep above other windows"
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        accessory.view = pin
        panel.addTitlebarAccessoryViewController(accessory)

        model.$displayName.sink { [weak panel] in panel?.title = $0 }.store(in: &subscriptions)
        model.$pinned.sink { [weak panel, weak pin] pinned in
            panel?.level = pinned ? .floating : .normal
            pin?.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin",
                                 accessibilityDescription: "Above other windows")
        }.store(in: &subscriptions)
        model.$transparency.sink { [weak panel] in panel?.alphaValue = 1 - $0 }.store(in: &subscriptions)
        model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.resize() }
        }.store(in: &subscriptions)
    }

    @objc private func togglePin() { model.pinned.toggle() }

    func show() {
        resize()
        let area = (NSScreen.main?.visibleFrame ?? .zero).insetBy(dx: 20, dy: 20)
        panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width, y: area.maxY))
        panel.makeKeyAndOrderFront(nil)
    }

    func placeBesideBoard(_ board: NSRect, on screen: NSScreen) {
        let safe = screen.visibleFrame.insetBy(dx: 14, dy: 14)
        let width = panel.frame.width
        let right = board.maxX + 14
        let left = board.minX - width - 14
        let x = right + width <= safe.maxX ? right
            : left >= safe.minX ? left : max(safe.minX, safe.maxX - width)
        let top = max(safe.minY + panel.frame.height, min(safe.maxY, board.maxY))
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: top))
    }

    private func resize() {
        content.layoutSubtreeIfNeeded()
        let fitted = content.fittingSize
        guard fitted.height > 0 else { return }
        let desired = panel.frameRect(forContentRect: NSRect(origin: .zero, size: fitted)).size
        let oldFrame = panel.frame
        guard abs(oldFrame.height - desired.height) > 0.5 || abs(oldFrame.width - desired.width) > 0.5 else {
            return
        }
        panel.setFrame(NSRect(x: oldFrame.maxX - desired.width, y: oldFrame.maxY - desired.height,
                              width: desired.width, height: desired.height), display: true)
    }
}

@main
struct PognaliApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = PognaliDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
