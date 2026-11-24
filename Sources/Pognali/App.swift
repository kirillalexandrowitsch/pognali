import AppKit
import Combine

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
        applicationMenu.addItem(withTitle: "Завершить Погнали",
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
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let panel = controller?.panel else { return true }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.orderFrontRegardless()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        analysis?.close()
    }

    // The overlay can lose its regular window during a Space transition or a resize.
    // The close button and Quit command explicitly end this session.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@MainActor
final class PanelController {
    let panel: NSPanel
    private let model: PanelModel
    private let content: PanelView
    private var subscriptions = Set<AnyCancellable>()
    private var lastDisclosure: PanelModel.Disclosure?
    private var animatingFrame = false
    private var resizeScheduled = false

    init(model: PanelModel) {
        self.model = model
        content = PanelView(model: model)
        let panel = AssistantPanel(contentRect: NSRect(x: 0, y: 0, width: PanelView.width, height: 114),
                                   styleMask: [.titled, .closable, .miniaturizable, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        self.panel = panel
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.configureAsAssistantOverlay(level: .statusBar)
        panel.collectionBehavior.insert(.fullScreenDisallowsTiling)
        panel.appearance = NSAppearance(named: .aqua)
        panel.backgroundColor = .white
        panel.contentView = content
        panel.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Погнали"
        panel.standardWindowButton(.zoomButton)?.isEnabled = false
        panel.dismissDisclosure = { [weak model] in
            guard let model, model.disclosure != nil else { return false }
            model.disclosure = nil
            return true
        }

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak panel] _ in
                guard let panel, panel.isVisible, !panel.isMiniaturized else { return }
                panel.orderFrontRegardless()
            }.store(in: &subscriptions)
        model.$transparency.sink { [weak panel] in panel?.alphaValue = 1 - $0 }.store(in: &subscriptions)
        model.objectWillChange.sink { [weak self] _ in
            self?.scheduleResize()
        }.store(in: &subscriptions)
    }

    func show() {
        resize()
        let area = (NSScreen.main?.visibleFrame ?? .zero).insetBy(dx: 20, dy: 20)
        panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width, y: area.maxY))
        panel.orderFrontRegardless()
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

    private func scheduleResize() {
        guard !resizeScheduled else { return }
        resizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeScheduled = false
            self.resize()
        }
    }

    private func resize() {
        guard !animatingFrame else { return }
        let disclosure = model.disclosure
        let animate = disclosure != lastDisclosure && panel.isVisible &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let closing = animate && disclosure == nil
        content.update(keepDisclosureVisible: closing ? lastDisclosure : nil, animateDisclosure: animate)
        lastDisclosure = disclosure
        let height = closing ? content.collapsedHeight : content.contentHeight
        guard height > 0 else { return }
        let fittingRect = NSRect(x: 0, y: 0, width: PanelView.width, height: height)
        let desired = panel.frameRect(forContentRect: fittingRect).size
        let oldFrame = panel.frame
        var target = NSRect(x: oldFrame.maxX - desired.width, y: oldFrame.maxY - desired.height,
                            width: desired.width, height: desired.height)
        if disclosure == .levels, let available = panel.screen?.visibleFrame, desired.height <= available.height {
            target.origin.y = min(max(target.origin.y, available.minY), available.maxY - desired.height)
        }
        let frameChanged = abs(oldFrame.height - desired.height) > 0.5 ||
                           abs(oldFrame.width - desired.width) > 0.5
        if frameChanged {
            animatingFrame = animate
            panel.setFrame(target, display: true, animate: animate)
            animatingFrame = false
        }
        if animate {
            // Apply capture or settings changes arriving while AppKit resized the window.
            scheduleResize()
        }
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
