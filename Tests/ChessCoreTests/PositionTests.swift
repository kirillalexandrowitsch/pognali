import XCTest
@testable import ChessCore

final class PositionTests: XCTestCase {
    func testLegalMoveExistenceAndFENInputLimit() throws {
        XCTAssertTrue(Position.initial.hasLegalMoves)
        let mate = try XCTUnwrap(Position(fen: "7k/6Q1/6K1/8/8/8/8/8 b - - 0 1"))
        let stalemate = try XCTUnwrap(Position(fen: "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1"))
        XCTAssertFalse(mate.hasLegalMoves)
        XCTAssertFalse(stalemate.hasLegalMoves)
        XCTAssertNil(Position(fen: String(repeating: " ", count: 1024) + Position.initial.fen))
    }

    func testStartingPositionPerft() {
        let position = Position.initial
        XCTAssertEqual(position.legalMoves().count, 20)
        let twoPly = position.legalMoves().map { position.applying($0).legalMoves().count }.reduce(0, +)
        XCTAssertEqual(twoPly, 400)
        let threePly = position.legalMoves().map { move in
            let next = position.applying(move)
            return next.legalMoves().map { next.applying($0).legalMoves().count }.reduce(0, +)
        }.reduce(0, +)
        XCTAssertEqual(threePly, 8902)
    }

    func testTrackerFollowsTwoMovesBetweenFrames() {
        var tracker = PositionTracker()
        XCTAssertEqual(tracker.observe(Position.initial.board), .initial)
        let first = Position.initial.playing(Move(uci: "e2e4")!)!
        let second = first.playing(Move(uci: "e7e5")!)!
        XCTAssertEqual(tracker.observe(second.board), second)
        XCTAssertEqual(tracker.moves.map(\.uci), ["e2e4", "e7e5"])
    }

    func testCastlingAndEnPassant() {
        let castling = Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")!
        XCTAssertEqual(castling.playing(Move(uci: "e1g1")!)?.fen,
                       "r3k2r/8/8/8/8/8/8/R4RK1 b kq - 1 1")
        let throughCheck = Position(fen: "1k3r2/8/8/8/8/8/8/R3K2R w KQ - 0 1")!
        XCTAssertNil(throughCheck.playing(Move(uci: "e1g1")!))
        let enPassant = Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2")!
        XCTAssertEqual(enPassant.playing(Move(uci: "e5d6")!)?.fen,
                       "4k3/8/3P4/8/8/8/8/4K3 b - - 0 2")
    }

    func testPromotionAndKingSafety() {
        let promotion = Position(fen: "7k/P7/8/8/8/8/8/4K3 w - - 0 1")!
        XCTAssertEqual(promotion.playing(Move(uci: "a7a8n")!)?.fen,
                       "N6k/8/8/8/8/8/8/4K3 b - - 0 1")
        XCTAssertNil(promotion.playing(Move(uci: "a7a8")!))
        XCTAssertNil(Position(fen: "8/8/8/8/8/8/4k3/4K3 w - - 0 1"))
    }
}
