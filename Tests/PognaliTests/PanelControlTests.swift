import AppKit
import AVFoundation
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
    func testCaptureProtectionCoversTheWindowFrameWhenSettingsResizeIt() async throws {
        _ = NSApplication.shared
        let model = PanelModel()
        let controller = PanelController(model: model)
        let panel = controller.panel
        if #available(macOS 27, *) {
            XCTAssertEqual(panel.sharingType, .none)
            XCTAssertTrue(panel.isOpaque)
            XCTAssertEqual(panel.backgroundColor, .white)
            let initialHeight = panel.frame.height
            model.disclosure = .settings
            await afterQueuedRedraw()
            XCTAssertGreaterThan(panel.frame.height, initialHeight)
            XCTAssertEqual(panel.sharingType, .none)
            XCTAssertTrue(panel.isOpaque)
            return
        }
        var frameView = try XCTUnwrap(panel.contentView)
        while let parent = frameView.superview {
            frameView = parent
        }
        let mask = try XCTUnwrap(frameView.layer?.mask as? AVSampleBufferDisplayLayer)
        XCTAssertTrue(mask.preventsCapture)
        XCTAssertEqual(mask.frame.size, panel.frame.size)
        let initialHeight = mask.frame.height

        model.disclosure = .settings
        await afterQueuedRedraw()
        let expandedHeight = mask.frame.height
        XCTAssertGreaterThan(expandedHeight, initialHeight)
        XCTAssertEqual(mask.frame.size, panel.frame.size)

        model.disclosure = nil
        await afterQueuedRedraw()
        XCTAssertLessThan(mask.frame.height, expandedHeight)
        XCTAssertEqual(mask.frame.size, panel.frame.size)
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
    func testSettingsSwitchHintStyleAndRememberTheChoice() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = PanelModel(defaults: defaults)
        model.disclosure = .settings
        let content = PanelView(model: model)
        let picker = try XCTUnwrap(control("boardHintStyle", in: content, as: NSSegmentedControl.self))

        XCTAssertEqual(model.hintStyle, .squares)
        XCTAssertEqual(picker.selectedSegment, 0)
        XCTAssertTrue(picker.acceptsFirstMouse(for: nil))
        XCTAssertFalse(picker.isHiddenOrHasHiddenAncestor)

        picker.selectedSegment = 1
        XCTAssertTrue(picker.sendAction(picker.action, to: picker.target))
        let reopened = PanelModel(defaults: defaults)
        reopened.disclosure = .settings
        let reopenedContent = PanelView(model: reopened)
        let reopenedPicker = try XCTUnwrap(control("boardHintStyle", in: reopenedContent, as: NSSegmentedControl.self))
        XCTAssertEqual(reopened.hintStyle, .arrows)
        XCTAssertEqual(reopenedPicker.selectedSegment, 1)

        picker.selectedSegment = 0
        XCTAssertTrue(picker.sendAction(picker.action, to: picker.target))
        XCTAssertEqual(PanelModel(defaults: defaults).hintStyle, .squares)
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
    func testCapturePermissionButtonKeepsPaddingAroundItsLabel() throws {
        _ = NSApplication.shared
        let model = PanelModel()
        model.permissionNeeded = true
        if #available(macOS 15.2, *) {
            model.statusTitle = "Window access required"
            model.statusDetail = "Share the window with the chessboard"
        } else {
            model.statusTitle = "Screen access required"
            model.statusDetail = "Allow screen capture in macOS settings"
        }
        let controller = PanelController(model: model)
        let panel = controller.panel
        controller.show()
        defer { panel.orderOut(nil) }
        let content = try XCTUnwrap(panel.contentView)
        content.layoutSubtreeIfNeeded()
        let permission = try XCTUnwrap(button("capturePermission", in: content))
        XCTAssertFalse(permission.isHiddenOrHasHiddenAncestor)
        let font = try XCTUnwrap(permission.font)
        let titleWidth = (permission.title as NSString).size(withAttributes: [.font: font]).width
        XCTAssertGreaterThanOrEqual(permission.bounds.width - titleWidth, 16)
    }

    @MainActor
    func testPanelKeepsItsFittingSizeWhenAppKitRequestsAnotherSize() async {
        _ = NSApplication.shared
        let model = PanelModel()
        model.permissionNeeded = true
        let controller = PanelController(model: model)
        let panel = controller.panel
        controller.show()
        defer { panel.orderOut(nil) }
        let compactSize = panel.frame.size

        panel.setContentSize(NSSize(width: PanelView.width, height: 0))
        XCTAssertEqual(panel.frame.size, compactSize)
        panel.setContentSize(NSSize(width: PanelView.width, height: 520))
        XCTAssertEqual(panel.frame.size, compactSize)

        var proposedFrame = panel.frame
        proposedFrame.size = NSSize(width: PanelView.width + 100, height: 550)
        panel.setFrame(proposedFrame, display: false)
        XCTAssertEqual(panel.frame.size, compactSize)
        panel.setFrame(proposedFrame, display: false, animate: false)
        XCTAssertEqual(panel.frame.size, compactSize)

        let newOrigin = NSPoint(x: panel.frame.minX - 20, y: panel.frame.minY)
        panel.setFrameOrigin(newOrigin)
        XCTAssertEqual(panel.frame.origin, newOrigin)
        XCTAssertEqual(panel.frame.size, compactSize)

        model.disclosure = .settings
        await afterQueuedRedraw()
        let settingsSize = panel.frame.size
        XCTAssertGreaterThan(settingsSize.height, compactSize.height)
        panel.setContentSize(NSSize(width: PanelView.width + 100, height: 520))
        XCTAssertEqual(panel.frame.size, settingsSize)

        model.disclosure = nil
        await afterQueuedRedraw()
        XCTAssertEqual(panel.frame.size, compactSize)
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
        control(identifier, in: view, as: NSButton.self)
    }

    @MainActor
    private func control<Control: NSControl>(_ identifier: String, in view: NSView, as type: Control.Type) -> Control? {
        if let control = view as? Control, control.identifier?.rawValue == identifier { return control }
        for subview in view.subviews {
            if let control = control(identifier, in: subview, as: type) { return control }
        }
        return nil
    }
}
