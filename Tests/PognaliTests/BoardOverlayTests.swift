import AppKit
import ChessCore
@testable import Pognali
import XCTest

final class BoardOverlayTests: XCTestCase {
    @MainActor
    func testFramesCoverRecommendedSquaresInCocoaCoordinates() throws {
        let move = try XCTUnwrap(Move(uci: "c2c4"))
        let board = NSRect(x: -720, y: 120, width: 640, height: 640)
        let white = BoardOverlay.frames(for: move, bottom: .white, board: board)
        let black = BoardOverlay.frames(for: move, bottom: .black, board: board)
        XCTAssertEqual(white.origin, NSRect(x: -558, y: 202, width: 76, height: 76))
        XCTAssertEqual(white.destination, NSRect(x: -558, y: 362, width: 76, height: 76))
        XCTAssertEqual(black.origin, NSRect(x: -318, y: 602, width: 76, height: 76))
        XCTAssertEqual(black.destination, NSRect(x: -318, y: 442, width: 76, height: 76))
    }

    @MainActor
    func testSquarePanelPaintsABlackBorderWithoutInterceptingBoardClicks() throws {
        _ = NSApplication.shared
        let square = BoardSquarePanel(tint: 0.42)
        let view = try XCTUnwrap(square.contentView)
        let layer = try XCTUnwrap(view.layer)
        XCTAssertTrue(square.ignoresMouseEvents)
        XCTAssertFalse(square.canBecomeKey)
        XCTAssertTrue(square.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(square.collectionBehavior.contains(.canJoinAllApplications))
        XCTAssertEqual(square.level, .statusBar)
        XCTAssertEqual(layer.borderColor, NSColor.black.cgColor)
        XCTAssertEqual(layer.backgroundColor?.alpha ?? -1, 0.42, accuracy: 0.001)
        XCTAssertGreaterThan(layer.borderWidth, 0)
    }
}
