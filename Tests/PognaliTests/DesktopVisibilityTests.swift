import CoreGraphics
@testable import Pognali
import XCTest

final class DesktopVisibilityTests: XCTestCase {
    private let board = CGRect(x: 210, y: 120, width: 680, height: 680)
    private let browser = DesktopWindow(id: 1, owner: 10, bounds: CGRect(x: 0, y: 20, width: 1300, height: 900))
    private let codex = DesktopWindow(id: 2, owner: 20, bounds: CGRect(x: 0, y: 20, width: 1300, height: 900))
    private let assistant = DesktopWindow(id: 3, owner: 30, bounds: CGRect(x: 310, y: 220, width: 90, height: 90))

    func testSwitchingApplicationsRejectsTheSharedBrowserWindow() {
        let desktop = DesktopVisibility(windows: [codex, browser], foreground: codex.owner, assistant: assistant.owner)
        XCTAssertNil(desktop.visibleWindow(id: browser.id))
        XCTAssertNil(desktop.visibleWindow(containing: board, matching: browser.id))
    }

    func testAnotherWindowOfTheSameBrowserCanCoverTheBoard() {
        let covering = DesktopWindow(id: 4, owner: browser.owner,
                                     bounds: CGRect(x: 410, y: 400, width: 300, height: 300))
        let desktop = DesktopVisibility(windows: [covering, browser], foreground: browser.owner,
                                        assistant: assistant.owner)
        XCTAssertNil(desktop.visibleWindow(containing: board, matching: browser.id))
    }

    func testReturningToUncoveredBoardRestoresVisibilityEvenWithOwnPanelInFront() {
        let desktop = DesktopVisibility(windows: [assistant, browser, codex], foreground: browser.owner,
                                        assistant: assistant.owner)
        XCTAssertEqual(desktop.visibleWindow(containing: board, matching: browser.id), browser)
        let panelIsKey = DesktopVisibility(windows: [assistant, browser], foreground: assistant.owner,
                                           assistant: assistant.owner)
        XCTAssertEqual(panelIsKey.visibleWindow(containing: board, matching: browser.id), browser)
    }

    func testWindowOnOtherSpaceIsUnavailable() {
        let desktop = DesktopVisibility(windows: [codex], foreground: browser.owner, assistant: assistant.owner)
        XCTAssertNil(desktop.visibleWindow(id: browser.id))
    }
}
