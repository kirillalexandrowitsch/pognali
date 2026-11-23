import XCTest
@testable import ChessCore

final class EngineOutputTests: XCTestCase {
    func testMainLineAndScoreFromBlack() {
        let output = EngineOutput(info: "info depth 17 seldepth 22 multipv 1 score cp 28 nodes 80 pv e7e5 g1f3")
        XCTAssertEqual(output?.line.map(\.uci), ["e7e5", "g1f3"])
        XCTAssertEqual(output?.score?.display(for: .black), "-0,28")
    }

    func testIgnoresLogAndSecondaryLine() {
        XCTAssertNil(EngineOutput(info: "info string loading NNUE"))
        XCTAssertNil(EngineOutput(info: "info depth 17 multipv 2 score mate 3 pv a7a8q"))
    }
}
