import CoreGraphics
@testable import Pognali
import XCTest

final class CaptureGeometryTests: XCTestCase {
    func testDirtyRectsAreComparedInSurfacePixelsAndMissingEvidenceFallsBack() {
        let frame = WindowFrameGeometry(imageSize: CGSize(width: 1000, height: 800),
                                        contentRect: CGRect(x: 10, y: 15, width: 450, height: 350),
                                        backingScale: 2, screenRect: nil, contentScale: 1)
        let board = CGRect(x: 100, y: 100, width: 300, height: 300)
        XCTAssertTrue(frame.isOutsideChanges(board, dirtyRects: [CGRect(x: 100, y: 130, width: 10, height: 10)]))
        XCTAssertFalse(frame.isOutsideChanges(board, dirtyRects: [CGRect(x: 120, y: 130, width: 10, height: 10)]))
        XCTAssertFalse(frame.isOutsideChanges(board, dirtyRects: []))
        XCTAssertFalse(frame.isOutsideChanges(board, dirtyRects: [.infinite]))
    }

    func testProjectsWindowPixelsIntoTheVisibleContentWithoutTheShadow() throws {
        let visible = CGRect(x: 0, y: 33, width: 1470, height: 923)
        let wholeWindow = CGRect(x: -1, y: 32, width: 1472, height: 925)
        let frame = WindowFrameGeometry(imageSize: CGSize(width: 2944, height: 1850),
                                        contentRect: CGRect(x: 0, y: 0, width: 1470, height: 923),
                                        backingScale: 2, screenRect: visible, contentScale: 1)
        let board = CGRect(x: 458, y: 292, width: 1408, height: 1408)
        let screenBounds = try XCTUnwrap(frame.screenBounds(for: wholeWindow))
        let onScreen = CaptureGeometry.project(CaptureGeometry.normalize(board, in: frame.contentInRaster),
                                               into: screenBounds)

        XCTAssertEqual(onScreen.minX, 229, accuracy: 0.001)
        XCTAssertEqual(onScreen.minY, 179, accuracy: 0.001)
        XCTAssertEqual(onScreen.size, CGSize(width: 704, height: 704))
        XCTAssertEqual(frame.coverageMargin(in: screenBounds), .zero)
        XCTAssertNil(frame.screenBounds(for: wholeWindow.offsetBy(dx: 30, dy: 0)))
    }

    func testCropKeepsTheFractionalOriginAndExtentOfResampledContent() {
        let visible = CGRect(x: -1700, y: 30, width: 1470, height: 922)
        let frame = WindowFrameGeometry(imageSize: CGSize(width: 2940, height: 1850),
                                        contentRect: CGRect(x: 0.625, y: 1.25, width: 1469.25, height: 921.5),
                                        backingScale: 2, screenRect: visible, contentScale: 0.9995)

        XCTAssertEqual(frame.crop, CGRect(x: 1, y: 2, width: 2939, height: 1844))
        XCTAssertEqual(frame.contentInRaster, CGRect(x: 0.25, y: 0.5, width: 2938.5, height: 1843))
        let margin = frame.coverageMargin(in: visible)
        XCTAssertGreaterThan(margin.width, 0.5)
        XCTAssertGreaterThan(margin.height, 0.5)
    }

    func testProjectsCapturedBoardFromWindowOntoSecondaryDisplay() {
        let image = CGRect(x: 0, y: 0, width: 1400, height: 900)
        let board = CGRect(x: 300, y: 120, width: 700, height: 700)
        let window = CGRect(x: -1580, y: -120, width: 1400, height: 900)
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)

        let onScreen = CaptureGeometry.project(CaptureGeometry.normalize(board, in: image), into: window)
        XCTAssertEqual(onScreen, CGRect(x: -1280, y: 0, width: 700, height: 700))
        let overlay = CaptureGeometry.project(CaptureGeometry.normalize(onScreen, in: display), into: display)
        XCTAssertEqual(overlay.minX, onScreen.minX, accuracy: 0.001)
        XCTAssertEqual(overlay.minY, onScreen.minY, accuracy: 0.001)
        XCTAssertEqual(overlay.height, onScreen.height, accuracy: 0.001)
    }
}
