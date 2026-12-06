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
    func testFramesUseBothDimensionsAndShareTheHorizontalCellBoundary() throws {
        let move = try XCTUnwrap(Move(uci: "e2f2"))
        let board = NSRect(x: -942.3, y: 50.7, width: 1056.9, height: 1055.1)
        let frames = BoardOverlay.frames(for: move, bottom: .white, boardInBacking: board)

        XCTAssertEqual(frames.origin, NSRect(x: -414, y: 183, width: 132, height: 131))
        XCTAssertEqual(frames.destination, NSRect(x: -282, y: 183, width: 132, height: 131))
        XCTAssertEqual(frames.origin.maxX, frames.destination.minX)
    }

    @MainActor
    func testFramesShareTheVerticalCellBoundaryWhenHeightRoundingDiffers() throws {
        let move = try XCTUnwrap(Move(uci: "a7a8"))
        let board = NSRect(x: 0.2, y: 0.1, width: 213, height: 214)
        let frames = BoardOverlay.frames(for: move, bottom: .black, boardInBacking: board)

        XCTAssertEqual(frames.origin, NSRect(x: 187, y: 27, width: 26, height: 27))
        XCTAssertEqual(frames.destination, NSRect(x: 187, y: 0, width: 26, height: 27))
        XCTAssertEqual(frames.destination.maxY, frames.origin.minY)
    }

    @MainActor
    func testResampledOverlayCoversTheCellsFromTheReportedScreenshot() throws {
        let move = try XCTUnwrap(Move(uci: "e2e4"))
        let board = NSRect(x: -583, y: -173.5, width: 1408, height: 1405)
        let frames = BoardOverlay.frames(for: move, bottom: .white, boardInBacking: board,
                                         marginInBacking: CGSize(width: 1.001, height: 1.001))
        let photographedOrigin = NSRect(x: 120, y: 0, width: 176, height: 176)
        let photographedDestination = photographedOrigin.offsetBy(dx: 0, dy: 352)

        XCTAssertTrue(frames.origin.contains(photographedOrigin))
        XCTAssertTrue(frames.destination.contains(photographedDestination))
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

    @MainActor
    func testArrowShaftClearsTheOriginAndHasEvenPixelAlignedEdges() throws {
        let move = try XCTUnwrap(Move(uci: "e2e3"))
        let start = NSPoint(x: 32.25, y: 32.25)
        let end = NSPoint(x: start.x, y: 96)
        let path = try XCTUnwrap(BoardArrowPanel.path(for: move, from: start, to: end, cellSize: 64, scale: 2))
        XCTAssertEqual(path.bounds.maxY, end.y)
        XCTAssertEqual(path.bounds.midX, start.x)
        XCTAssertEqual(path.bounds.minY, 55.29, accuracy: 0.001)
        XCTAssertFalse(path.contains(NSPoint(x: start.x, y: 54)))
        XCTAssertTrue(path.contains(NSPoint(x: 25.25, y: 60)))
        XCTAssertTrue(path.contains(NSPoint(x: 39.25, y: 60)))
        XCTAssertFalse(path.contains(NSPoint(x: 24.75, y: 60)))
        XCTAssertFalse(path.contains(NSPoint(x: 39.75, y: 60)))
    }

    @MainActor
    func testKnightArrowTurnsAfterItsLongerLegInBothBoardOrientations() throws {
        let board = NSRect(x: 0, y: 0, width: 640, height: 672)
        for uci in ["g1f3", "b1d2"] {
            let move = try XCTUnwrap(Move(uci: Substring(uci)))
            for bottom in [Side.white, .black] {
                let frames = BoardOverlay.frames(for: move, bottom: bottom, boardInBacking: board)
                let start = NSPoint(x: frames.origin.midX, y: frames.origin.midY)
                let end = NSPoint(x: frames.destination.midX, y: frames.destination.midY)
                let corner = uci == "g1f3" ? NSPoint(x: start.x, y: end.y) : NSPoint(x: end.x, y: start.y)
                let path = try XCTUnwrap(BoardArrowPanel.path(for: move, from: start, to: end, cellSize: 80, scale: 1))
                XCTAssertTrue(path.contains(corner))
                XCTAssertTrue(path.contains(NSPoint(x: (start.x + corner.x) / 2, y: (start.y + corner.y) / 2)))
                XCTAssertTrue(path.contains(NSPoint(x: (end.x + corner.x) / 2, y: (end.y + corner.y) / 2)))
                XCTAssertFalse(path.contains(NSPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)))
                if uci == "g1f3" {
                    XCTAssertEqual(bottom == .white ? path.bounds.minX : path.bounds.maxX, end.x)
                } else {
                    XCTAssertEqual(bottom == .white ? path.bounds.maxY : path.bounds.minY, end.y)
                }
            }
        }
    }

    @MainActor
    func testSwitchingStyleReplacesVisiblePanelsAndRendersATranslucentOrangeArrow() throws {
        let application = NSApplication.shared
        let displayID = try XCTUnwrap(NSScreen.main?.displayID)
        let region = ScreenRegion(displayID: displayID, normalized: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4))
        let move = try XCTUnwrap(Move(uci: "e2e4"))
        let overlay = BoardOverlay()
        defer { overlay.hide() }

        func visibleHints() -> [BoardHintPanel] {
            application.windows.compactMap { $0.isVisible ? $0 as? BoardHintPanel : nil }
        }

        overlay.show(move, bottom: .white, region: region, style: .squares)
        XCTAssertEqual(visibleHints().filter { $0 is BoardSquarePanel }.count, 2)

        overlay.show(move, bottom: .white, region: region, style: .arrows)
        let hints = visibleHints()
        XCTAssertEqual(hints.count, 1)
        let arrow = try XCTUnwrap(hints.first as? BoardArrowPanel)
        XCTAssertTrue(arrow.ignoresMouseEvents)
        let canvas = try XCTUnwrap(arrow.contentView)
        let bitmap = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
        let shaft = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?
            .usingColorSpace(.sRGB))
        // AppKit converts the fill through the window's backing color space.
        XCTAssertTrue((0.02...0.12).contains(shaft.hueComponent))
        XCTAssertGreaterThan(shaft.saturationComponent, 0.45)
        XCTAssertEqual(shaft.alphaComponent, 0.72, accuracy: 0.01)
        XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, 0)

        overlay.show(move, bottom: .white, region: region, style: .squares)
        XCTAssertFalse(arrow.isVisible)
        XCTAssertEqual(visibleHints().filter { $0 is BoardSquarePanel }.count, 2)
        overlay.hide()
        XCTAssertTrue(visibleHints().isEmpty)
    }
}
