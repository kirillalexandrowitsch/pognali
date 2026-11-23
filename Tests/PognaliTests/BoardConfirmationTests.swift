import ChessCore
import Foundation
@testable import Pognali
import XCTest

final class BoardConfirmationTests: XCTestCase {
    func testCountsOnlyNewCaptureSamples() {
        let board = observation()
        var confirmation = BoardConfirmation()
        let now = ContinuousClock.now
        let first = CaptureSample(capturedAt: now - .milliseconds(200))
        let second = CaptureSample(capturedAt: now)

        XCTAssertEqual(confirmation.record(board, sample: first), 1)
        XCTAssertNil(confirmation.record(board, sample: first))
        XCTAssertEqual(confirmation.record(board, sample: second), 2)
        XCTAssertNil(confirmation.record(board, sample: first))
    }

    func testExpiredSamplesAndChangedOrientationCannotConfirmCandidate() {
        var confirmation = BoardConfirmation()
        let now = ContinuousClock.now
        XCTAssertNil(confirmation.record(observation(), sample: CaptureSample(capturedAt: now - .seconds(3))))
        XCTAssertEqual(confirmation.record(observation(), sample: CaptureSample(capturedAt: now - .milliseconds(200))), 1)
        XCTAssertEqual(confirmation.record(observation(bottom: .black), sample: CaptureSample(capturedAt: now)), 1)
    }

    private func observation(bottom: Side = .white) -> ObservedBoard {
        ObservedBoard(geometry: BoardGeometry(rect: CGRect(x: 0, y: 0, width: 400, height: 400)),
                      cells: Position.initial.board, labeledBottom: bottom)
    }
}
