import ChessCore
@testable import Pognali
import XCTest

final class BoardSessionTests: XCTestCase {
    func testSwitchingWindowsRecoversTurnEvenWhenThePiecesMatch() throws {
        let prior = try XCTUnwrap(Position(fen: "7k/6r1/8/8/8/8/1R6/K7 b - - 0 1"))
        let observation = observe(prior, last: try XCTUnwrap(Move(uci: "g6g7")))
        var session = BoardSession()
        session.useWindow(.init(id: 1, owner: 10))
        session.importPosition(prior, bottom: .white)

        session.useWindow(.init(id: 1, owner: 10))
        XCTAssertEqual(session.resolve(observation)?.turn, .black)

        session.useWindow(.init(id: 2, owner: 10))
        XCTAssertNil(session.bottom)
        XCTAssertEqual(session.resolve(observation)?.turn, .white)
    }

    func testUnhighlightedStartingLayoutResetsHistoryButALegalReturnKeepsIt() throws {
        var session = BoardSession()
        session.useWindow(.init(id: 1, owner: 10))
        XCTAssertEqual(session.resolve(observe(.initial)), .initial)
        var position = Position.initial
        for uci in ["g1f3", "g8f6", "f3g1", "f6g8"] {
            let move = try XCTUnwrap(Move(uci: uci[...]))
            position = try XCTUnwrap(position.playing(move))
            XCTAssertEqual(session.resolve(observe(position, last: move)), position)
        }
        XCTAssertEqual(session.tracker.moves.count, 4)

        XCTAssertEqual(session.resolve(observe(.initial, bottom: .black, labeled: false)), .initial)
        XCTAssertTrue(session.tracker.moves.isEmpty)
        XCTAssertEqual(session.bottom, .black)
    }

    private func observe(_ position: Position, bottom: Side = .white, last: Move? = nil,
                         labeled: Bool = true) -> ObservedBoard {
        func screenIndex(_ square: Square) -> Int {
            let whiteIndex = (7 - square.rank) * 8 + square.file
            return bottom == .white ? whiteIndex : 63 - whiteIndex
        }
        var cells = [Piece?](repeating: nil, count: 64)
        for index in position.board.indices {
            let square = Square(file: index % 8, rank: index / 8)!
            cells[screenIndex(square)] = position.board[index]
        }
        let highlights = last.map { [screenIndex($0.from), screenIndex($0.to)] } ?? []
        return ObservedBoard(geometry: BoardGeometry(rect: CGRect(x: 0, y: 0, width: 400, height: 400)),
                             cells: cells, highlighted: highlights, labeledBottom: labeled ? bottom : nil)
    }
}
