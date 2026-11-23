import ChessCore
import Foundation
@testable import Pognali
import XCTest

final class StockfishTests: XCTestCase {
    @MainActor
    func testRealEngineReplacesInFlightAnalysis() async throws {
        let path = ProcessInfo.processInfo.environment["POGNALI_TEST_STOCKFISH"]
        guard let path, FileManager.default.isExecutableFile(atPath: path) else {
            throw XCTSkip("Build the app or point POGNALI_TEST_STOCKFISH to Stockfish 19")
        }
        let engine = Stockfish(executable: URL(fileURLWithPath: path))
        defer { engine.close() }

        let first = SearchRequest(id: UUID(), base: .initial, moves: [])
        let white = try XCTUnwrap(Move(uci: "e2e4"))
        let black = try XCTUnwrap(Move(uci: "e7e5"))
        let second = SearchRequest(id: UUID(), base: .initial, moves: [white, black])
        let afterWhite = try XCTUnwrap(Position.initial.playing(white))
        let afterBlack = try XCTUnwrap(afterWhite.playing(black))
        let finished = expectation(description: "Stockfish completed the second position")
        var requestedSecond = false

        engine.onLine = { id, output in
            guard let suggestion = output.line.first else { return }
            if id == first.id {
                XCTAssertFalse(requestedSecond, "An old position published after it was replaced")
                XCTAssertNotNil(Position.initial.playing(suggestion))
                requestedSecond = true
                engine.analyze(second)
            } else if id == second.id {
                XCTAssertNotNil(afterBlack.playing(suggestion))
            } else {
                XCTFail("Unexpected position ID")
            }
        }
        engine.onBestMove = { id, move in
            XCTAssertEqual(id, second.id)
            XCTAssertTrue(requestedSecond)
            XCTAssertNotNil(move.flatMap { afterBlack.playing($0) })
            finished.fulfill()
        }
        engine.onError = { message in
            XCTFail(message)
            finished.fulfill()
        }
        engine.analyze(first)

        await fulfillment(of: [finished], timeout: 10)
    }
}
