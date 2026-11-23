import AppKit
import ChessCore
@testable import Pognali
import XCTest

final class BoardOverlayTests: XCTestCase {
    @MainActor
    func testFramesCoverRecommendedSquaresInCocoaCoordinates() throws {
        let move = try XCTUnwrap(Move(uci: "c2c4"))
        let board = NSRect(x: -720, y: 120, width: 640, height: 640)
        let white = BoardOverlay.frames(for: move, bottom: .white, boardInBacking: board)
        let black = BoardOverlay.frames(for: move, bottom: .black, boardInBacking: board)
        XCTAssertEqual(white.origin, NSRect(x: -560, y: 200, width: 80, height: 80))
        XCTAssertEqual(white.destination, NSRect(x: -560, y: 360, width: 80, height: 80))
        XCTAssertEqual(black.origin, NSRect(x: -320, y: 600, width: 80, height: 80))
        XCTAssertEqual(black.destination, NSRect(x: -320, y: 440, width: 80, height: 80))
    }

    @MainActor
    func testFramesStaySquareAndCenteredWhenBoardDimensionsAreFractional() throws {
        let move = try XCTUnwrap(Move(uci: "e2e4"))
        for side in [213.0, 1056.9, 1472.4, 1619.8] {
            let board = NSRect(x: -942.3, y: 50.7, width: side, height: side - 1.8)
            let cells = BoardGeometry(rect: NSRect(origin: .zero, size: board.size))
            let frames = BoardOverlay.frames(for: move, bottom: .white, boardInBacking: board)
            for (frame, square) in [(frames.origin, move.from), (frames.destination, move.to)] {
                let cell = cells.cell(square: square, bottom: .white)
                XCTAssertEqual(frame, frame.integral)
                XCTAssertEqual(frame.width, frame.height)
                XCTAssertEqual(frame.width, (board.height / 8).rounded(.down))
                XCTAssertEqual(frame.midX, board.minX + cell.midX, accuracy: 0.5)
                XCTAssertEqual(frame.midY, board.maxY - cell.midY, accuracy: 0.5)
            }
        }
    }

    @MainActor
    func testResizedDestinationRendersAnEvenBorderAndTransparentCenter() throws {
        _ = NSApplication.shared
        let square = BoardSquarePanel(tint: 0)
        let rect = NSRect(x: 100.5, y: 120.5, width: 63.5, height: 63.5)
        square.setOutlineFrame(rect)
        XCTAssertEqual(square.frame, rect.integral)
        let view = try XCTUnwrap(square.contentView)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.bounds.size, NSSize(width: 64, height: 64))
        let layer = try XCTUnwrap(view.layer)
        let outline = try XCTUnwrap(layer.sublayers?.first)
        XCTAssertEqual(outline.frame, NSRect(x: 0.5, y: 0.5, width: 63.5, height: 63.5))
        let buffer = try XCTUnwrap(CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
                                             bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                CGBitmapInfo.byteOrder32Big.rawValue))
        buffer.scaleBy(x: 2, y: 2)
        // AppKit flushes the backing layer at display time.
        view.displayIfNeeded()
        layer.render(in: buffer)
        let pixels = try XCTUnwrap(buffer.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * 128 + x) * 4 + 3] }
        let horizontal = (0..<128).filter { alpha($0, 64) == 255 }
        let vertical = (0..<128).filter { alpha(64, $0) == 255 }
        XCTAssertEqual(horizontal, Array(1...6) + Array(122...127))
        XCTAssertEqual(vertical, Array(0...5) + Array(121...126))
        XCTAssertEqual(alpha(64, 64), 0)
    }

    @MainActor
    func testSquarePanelPaintsABlackBorderWithoutInterceptingBoardClicks() throws {
        _ = NSApplication.shared
        let square = BoardSquarePanel(tint: 0.12)
        let view = try XCTUnwrap(square.contentView)
        let layer = try XCTUnwrap(view.layer?.sublayers?.first)
        XCTAssertTrue(square.ignoresMouseEvents)
        XCTAssertFalse(square.canBecomeKey)
        XCTAssertTrue(square.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(square.collectionBehavior.contains(.canJoinAllApplications))
        XCTAssertEqual(square.level, .statusBar)
        XCTAssertEqual(layer.borderColor, NSColor.black.cgColor)
        XCTAssertEqual(layer.backgroundColor?.alpha ?? -1, 0.12, accuracy: 0.001)
        XCTAssertGreaterThan(layer.borderWidth, 0)
    }
}
