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

        more.performClick(nil)
        XCTAssertTrue(model.menuOpen)
        await afterQueuedRedraw()
        XCTAssertGreaterThan(panel.frame.height, collapsedHeight + 50)

        more.performClick(nil)
        XCTAssertFalse(model.menuOpen)
        await afterQueuedRedraw()
        XCTAssertEqual(panel.frame.height, collapsedHeight, accuracy: 1)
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
