import CoreGraphics
import XCTest
@testable import ChessCore

final class PositionRecoveryTests: XCTestCase {
    func testAmbiguousPromotionKeepsThePositionWithoutInventingHistory() throws {
        let initial = try XCTUnwrap(Position(fen: "1r5k/P7/8/8/8/8/8/7K w - - 0 1"))
        let promote = try XCTUnwrap(Move(uci: "a7a8q"))
        let reply = try XCTUnwrap(Move(uci: "b8a8"))
        let expected = try XCTUnwrap(initial.playing(promote)?.playing(reply))
        var tracker = PositionTracker()
        tracker.reset(to: initial)
        XCTAssertEqual(tracker.observe(expected.board, turn: expected.turn), expected)
        XCTAssertEqual(tracker.base, expected)
        XCTAssertTrue(tracker.moves.isEmpty)
        XCTAssertFalse(tracker.shouldRecheckTurn(expected.turn.opposite))
    }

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

    func testKeepsVerifiedMovesWhenTheHighlightLagsBehindThePieces() throws {
        let line = try replay(["e2e4", "e7e5", "g1f3", "b8c6"])
        var tracker = PositionTracker()
        let first = line[0]
        XCTAssertEqual(tracker.observe(observation(first.position, bottom: .white, last: first.move),
                                       bottom: .white), .white)

        for index in [1, 3] {
            let entry = line[index]
            let stale = observation(entry.position, bottom: .white, last: first.move)
            XCTAssertEqual(stale.turnHint, .black)
            for _ in 0..<2 {
                XCTAssertEqual(tracker.observe(stale, bottom: .white), .white)
                XCTAssertEqual(tracker.position, entry.position)
            }
        }
        XCTAssertEqual(tracker.base, .initial)
        XCTAssertEqual(tracker.moves, line.map(\.move))
    }

    func testCorrectsSnapshotWhenTheHighlightCatchesUpOnTheSameBoard() throws {
        let line = try replay(["e2e4", "e7e5", "g1f3", "b8c6"])
        let entry = line[3]
        var tracker = PositionTracker()

        let stale = observation(entry.position, bottom: .white, last: line[2].move)
        XCTAssertEqual(tracker.observe(stale, bottom: .white), .white)
        XCTAssertEqual(tracker.position?.turn, .black)
        XCTAssertTrue(tracker.shouldRecheckTurn(.white))

        let updated = observation(entry.position, bottom: .white, last: entry.move)
        XCTAssertEqual(tracker.observe(updated, bottom: .white), .white)
        XCTAssertEqual(tracker.position?.turn, .white)
        XCTAssertEqual(tracker.position?.board, entry.position.board)
    }

    func testInfersTurnFromNextMoveEvenWithAStaleHighlight() throws {
        let line = try replay(["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6"])
        var tracker = PositionTracker()
        XCTAssertNil(tracker.observe(observation(line[4].position, bottom: .white), bottom: .white))
        let stale = observation(line[5].position, bottom: .white, last: line[4].move)
        XCTAssertEqual(tracker.observe(stale, bottom: .white), .white)
        XCTAssertEqual(tracker.position?.turn, .white)
        XCTAssertEqual(tracker.moves, [line[5].move])
    }

    func testRejectsHighlightedMoveWithABlockedPath() throws {
        let position = try XCTUnwrap(Position(fen: "r3k3/p7/8/8/8/8/8/4K3 w - - 0 42"))
        let impossible = try XCTUnwrap(Move(uci: "a5a8"))
        var tracker = PositionTracker()
        XCTAssertNil(tracker.observe(observation(position, bottom: .white, last: impossible), bottom: .white))
        XCTAssertNil(tracker.position)
    }

    func testRecoversFromHighlightedCastlingAndPromotion() throws {
        let examples = [
            ("5rk1/8/8/8/8/8/8/R3K3 w - - 0 42", "e8g8"),
            ("Q7/8/4k3/8/8/8/8/4K3 b - - 0 42", "b7a8q")
        ]
        for (fen, uci) in examples {
            let position = try XCTUnwrap(Position(fen: fen))
            let move = try XCTUnwrap(Move(uci: uci[...]))
            var tracker = PositionTracker()
            XCTAssertEqual(tracker.observe(observation(position, bottom: .black, last: move),
                                           bottom: .black), .black)
            XCTAssertEqual(tracker.position?.turn, position.turn)
        }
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
