import AppKit
@testable import Pognali
import XCTest

final class PanelControlTests: XCTestCase {
    @MainActor
    func testAutoanalysisCanBeEnabledBeforeTheBoardIsFound() throws {
        _ = NSApplication.shared
        let model = PanelModel()
        let content = PanelView(model: model)
        let toggle = try XCTUnwrap(button("autoAnalysis", in: content))

        XCTAssertEqual(model.statusTitle, "Find the board")
        XCTAssertFalse(model.canAnalyze)
        XCTAssertTrue(toggle.isEnabled)
        XCTAssertTrue(toggle.acceptsFirstMouse(for: nil))

        toggle.performClick(nil)
        XCTAssertTrue(model.analysisEnabled)
        toggle.performClick(nil)
        XCTAssertFalse(model.analysisEnabled)
    }

    @MainActor
    func testMoreButtonExpandsAndCollapsesThePanel() async throws {
        _ = NSApplication.shared
        let model = PanelModel()
        let controller = PanelController(model: model)
        let panel = controller.panel
        let content = try XCTUnwrap(panel.contentView as? PanelView)
        let more = try XCTUnwrap(button("more", in: content))
        let collapsedHeight = panel.frame.height
        XCTAssertGreaterThan(collapsedHeight, 100)
        XCTAssertTrue(more.acceptsFirstMouse(for: nil))
        content.layoutSubtreeIfNeeded()
        let hitPoint = more.convert(NSPoint(x: more.bounds.midX, y: more.bounds.midY), to: content.superview)
        XCTAssertTrue(content.hitTest(hitPoint) === more, "The whole menu button is clickable")

        more.performClick(nil)
        XCTAssertEqual(model.disclosure, .settings)
        await afterQueuedRedraw()
        XCTAssertGreaterThan(panel.frame.height, collapsedHeight + 50)

        more.performClick(nil)
        XCTAssertNil(model.disclosure)
        await afterQueuedRedraw()
        XCTAssertEqual(panel.frame.height, collapsedHeight, accuracy: 1)
    }

    @MainActor
    func testLevelPickerShowsEverySkillLevelAndRestoresZero() async throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(7, forKey: "playLevel")
        let model = PanelModel(defaults: defaults)
        let controller = PanelController(model: model)
        let panel = controller.panel
        let content = try XCTUnwrap(panel.contentView as? PanelView)
        let trigger = try XCTUnwrap(button("playLevel", in: content))
        let collapsedHeight = panel.frame.height
        XCTAssertEqual(trigger.title, "Stockfish 20")
        XCTAssertTrue(trigger.acceptsFirstMouse(for: nil))

        trigger.performClick(nil)
        await afterQueuedRedraw()
        XCTAssertEqual(model.disclosure, .levels)
        XCTAssertGreaterThan(panel.frame.height, collapsedHeight + 250)
        let choices = try (0...20).map { try XCTUnwrap(button("level-\($0)", in: content)) }
        XCTAssertEqual(choices.map(\.title), (0...20).map { "Stockfish \($0)" })
        XCTAssertNil(button("level-21", in: content))
        XCTAssertEqual(choices.last?.state, .on)
        XCTAssertTrue(choices.allSatisfy { !$0.isHiddenOrHasHiddenAncestor && $0.bounds.height >= 33 })

        choices[0].performClick(nil)
        await afterQueuedRedraw()
        XCTAssertNil(model.disclosure)
        XCTAssertFalse(model.analysisEnabled)
        XCTAssertEqual(trigger.title, "Stockfish 0")
        XCTAssertEqual(PanelModel(defaults: defaults).playLevel, model.playLevel)
        XCTAssertEqual(panel.frame.height, collapsedHeight, accuracy: 1)

        trigger.performClick(nil)
        await afterQueuedRedraw()
        XCTAssertEqual(choices[0].state, .on)
        XCTAssertEqual(choices.last?.state, .off)
        panel.cancelOperation(nil)
        await afterQueuedRedraw()
        XCTAssertNil(model.disclosure)
    }

    @MainActor
    func testTemporaryLossOfRegularWindowsDoesNotQuitAssistant() {
        let delegate = PognaliDelegate()
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }

    @MainActor
    func testPanelDisablesUserResizingAndZoom() throws {
        _ = NSApplication.shared
        let controller = PanelController(model: PanelModel())
        let panel = controller.panel
        let frame = panel.frame
        XCTAssertFalse(panel.styleMask.contains(.resizable))
        XCTAssertFalse(try XCTUnwrap(panel.standardWindowButton(.zoomButton)).isEnabled)
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenDisallowsTiling))
        panel.zoom(nil)
        panel.toggleFullScreen(nil)
        XCTAssertEqual(panel.frame, frame)
        XCTAssertFalse(panel.styleMask.contains(.fullScreen))
    }

    @MainActor
    func testPanelParticipatesInOtherAppsFullScreenSpacesWithoutAPin() {
        _ = NSApplication.shared
        let controller = PanelController(model: PanelModel())
        let panel = controller.panel
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertEqual(panel.level, .statusBar)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllApplications))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(panel.titlebarAccessoryViewControllers.isEmpty)
    }

    @MainActor
    private func afterQueuedRedraw() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @MainActor
    private func button(_ identifier: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.identifier?.rawValue == identifier { return button }
        for subview in view.subviews {
            if let button = button(identifier, in: subview) { return button }
        }
        return nil
    }
}
