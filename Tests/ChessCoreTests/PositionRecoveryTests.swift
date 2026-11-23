import CoreGraphics
import XCTest
@testable import ChessCore

final class PositionRecoveryTests: XCTestCase {
    func testJoinsGameInProgressWithEitherBoardOrientationAndTurn() throws {
        let line = try replay(["e2e4", "b8c6", "d2d4", "c6d4", "d1d4", "e7e5", "d4e5", "f8e7",
                               "e5g7", "e7f6", "g7g3", "g8h6", "g1f3", "h6f5", "e4f5", "d8e7",
                               "f1e2", "e7b4", "c2c3", "b4a5", "b2b4", "a5d5"])
        for bottom in [Side.white, .black] {
            for entry in line.suffix(2) {
                var tracker = PositionTracker()
                let observed = observation(entry.position, bottom: bottom, last: entry.move)
                XCTAssertEqual(tracker.observe(observed, bottom: nil), bottom)
                XCTAssertEqual(tracker.position?.board, entry.position.board)
                XCTAssertEqual(tracker.position?.turn, entry.position.turn)
                XCTAssertEqual(tracker.base, tracker.position)
                XCTAssertTrue(tracker.recoveredFromBoard)
            }
        }
    }

    func testRecoversAfterMissingSeveralMovesThenContinuesTracking() throws {
        let line = try replay(["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6", "b5a4"])
        var tracker = PositionTracker()
        tracker.reset(to: .initial)
        let recovered = line[5]
        XCTAssertEqual(tracker.observe(observation(recovered.position, bottom: .black, last: recovered.move),
                                       bottom: .white), .black)
        let base = try XCTUnwrap(tracker.base)
        let next = line[6]
        XCTAssertEqual(tracker.observe(observation(next.position, bottom: .black, last: next.move),
                                       bottom: .black), .black)
        XCTAssertEqual(tracker.position?.board, next.position.board)
        XCTAssertEqual(tracker.position?.turn, .black)
        XCTAssertEqual(tracker.base, base)
        XCTAssertEqual(tracker.moves, [next.move])
    }

    func testInfersTurnFromNextMoveIfLastMoveIsNotHighlighted() throws {
        let line = try replay(["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6"])
        var tracker = PositionTracker()
        XCTAssertNil(tracker.observe(observation(line[4].position, bottom: .white), bottom: nil))
        XCTAssertEqual(tracker.observe(observation(line[5].position, bottom: .white), bottom: nil), .white)
        XCTAssertEqual(tracker.position?.board, line[5].position.board)
        XCTAssertEqual(tracker.position?.turn, .white)
    }

    func testReturningToTheStartingLayoutKeepsTheVerifiedMoves() throws {
        let line = try replay(["g1f3", "g8f6", "f3g1", "f6g8"])
        var tracker = PositionTracker()
        for entry in line {
            XCTAssertEqual(tracker.observe(observation(entry.position, bottom: .white, last: entry.move),
                                           bottom: .white), .white)
        }
        XCTAssertEqual(tracker.position, line.last?.position)
        XCTAssertEqual(tracker.moves, line.map(\.move))
        XCTAssertFalse(tracker.recoveredFromBoard)
    }

    func testHighlightedDoublePushRestoresEnPassantOnTheFlippedBoard() throws {
        let position = try XCTUnwrap(Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 42"))
        var tracker = PositionTracker()
        let observed = observation(position, bottom: .black, last: try XCTUnwrap(Move(uci: "d7d5")),
                                   label: false)
        XCTAssertEqual(tracker.observe(observed, bottom: .white), .black)
        XCTAssertNotNil(tracker.position?.playing(try XCTUnwrap(Move(uci: "e5d6"))))
    }

    private func replay(_ moves: [String]) throws -> [(move: Move, position: Position)] {
        var position = Position.initial
        return try moves.map {
            let move = try XCTUnwrap(Move(uci: $0[...]))
            position = try XCTUnwrap(position.playing(move), "Illegal move \($0)")
            return (move, position)
        }
    }

    private func observation(_ position: Position, bottom: Side, last: Move? = nil,
                             label: Bool = true) -> ObservedBoard {
        func screenIndex(_ square: Square) -> Int {
            bottom == .white ? (7 - square.rank) * 8 + square.file : square.rank * 8 + 7 - square.file
        }
        var cells = [Piece?](repeating: nil, count: 64)
        for index in position.board.indices {
            let square = Square(file: index % 8, rank: index / 8)!
            cells[screenIndex(square)] = position.board[index]
        }
        let marks = last.map { [screenIndex($0.from), screenIndex($0.to)] } ?? []
        return ObservedBoard(geometry: BoardGeometry(rect: CGRect(x: 0, y: 0, width: 800, height: 800)),
                             cells: cells, highlighted: marks, labeledBottom: label ? bottom : nil)
    }
}
