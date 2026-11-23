import CoreGraphics
@testable import Pognali
import XCTest

final class CaptureGeometryTests: XCTestCase {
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
