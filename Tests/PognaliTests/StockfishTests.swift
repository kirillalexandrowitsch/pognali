import ChessCore
import Foundation
@testable import Pognali
import XCTest

final class StockfishTests: XCTestCase {
    @MainActor
    func testRestartsAfterAnOversizedUnterminatedLineAndParsesSplitOutput() async throws {
        let fixture = try makeEngine(responses: """
          uci) echo uciok ;;
          isready) echo readyok ;;
          go*)
            if [ "$launch" -eq 1 ]; then
              head -c 17000 /dev/zero | tr '\\000' x
            else
              printf 'info depth 8 score cp 20 pv e2'
              sleep 0.02
              printf 'e4\\nbestmove e2e4\\n'
            fi ;;
        """)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let engine = makeStockfish(fixture)
        defer { engine.close() }
        let request = SearchRequest(id: UUID(), base: .initial, moves: [])
        let info = expectation(description: "Split principal variation parsed")
        let finished = expectation(description: "Restarted engine returned the final move")
        engine.onLine = { id, output in
            XCTAssertEqual(id, request.id)
            XCTAssertEqual(output.line.first?.uci, "e2e4")
            info.fulfill()
        }
        engine.onBestMove = { id, move, result in
            XCTAssertEqual(id, request.id)
            XCTAssertEqual(move?.uci, "e2e4")
            XCTAssertEqual(result?.line.first, move)
            finished.fulfill()
        }
        engine.onError = { message in XCTFail(message) }
        engine.analyze(request)
        await fulfillment(of: [info, finished], timeout: 5, enforceOrder: true)
        XCTAssertEqual(try launchCount(fixture), 2)
    }

    @MainActor
    func testRestartsEngineWhenReadyReplyIsMissing() async throws {
        let fixture = try makeEngine(responses: """
          uci) echo uciok ;;
          isready) if [ "$launch" -gt 1 ]; then echo readyok; fi ;;
          go*) echo 'bestmove e2e4' ;;
        """)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let engine = makeStockfish(fixture)
        defer { engine.close() }
        let request = SearchRequest(id: UUID(), base: .initial, moves: [])
        let finished = expectation(description: "The restarted engine analyzed the same request")
        engine.onBestMove = { id, move, _ in
            XCTAssertEqual(id, request.id)
            XCTAssertEqual(move?.uci, "e2e4")
            finished.fulfill()
        }
        engine.onError = { message in XCTFail(message) }
        engine.analyze(request)

        await fulfillment(of: [finished], timeout: 5)
        XCTAssertEqual(try launchCount(fixture), 2)
    }

    @MainActor
    func testNewestRequestCanRecoverAfterThePreviousRequestAlreadyRestarted() async throws {
        let fixture = try makeEngine(responses: """
          uci) if [ "$launch" -gt 1 ]; then echo uciok; fi ;;
          isready) echo readyok ;;
          position*) position="$command" ;;
          'setoption name Skill Level value '*) skill="${command##* }" ;;
          'go movetime 2500') echo 'info depth 8 score cp 20 pv e2e4' ;;
          'go movetime 250')
            if [ "$skill:${position##* moves }" = '0:e2e4 e7e5' ]; then
              echo 'bestmove g1f3'
            else
              echo 'bestmove a2a3'
            fi ;;
        """)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let engine = makeStockfish(fixture)
        defer { engine.close() }
        let e4 = try XCTUnwrap(Move(uci: "e2e4"))
        let e5 = try XCTUnwrap(Move(uci: "e7e5"))
        let first = SearchRequest(id: UUID(), base: .initial, moves: [])
        let second = SearchRequest(id: UUID(), base: .initial, moves: [e4])
        let latest = SearchRequest(id: UUID(), base: .initial, moves: [e4, e5],
                                   level: try XCTUnwrap(PlayLevel(rawValue: 0)))
        let finished = expectation(description: "Only the latest position completed")
        engine.onLine = { id, _ in
            XCTAssertEqual(id, first.id)
            engine.analyze(second)
            engine.analyze(latest)
        }
        engine.onBestMove = { id, move, _ in
            XCTAssertEqual(id, latest.id)
            XCTAssertEqual(move?.uci, "g1f3")
            finished.fulfill()
        }
        engine.onError = { message in
            XCTFail(message)
            finished.fulfill()
        }
        engine.analyze(first)

        await fulfillment(of: [finished], timeout: 5)
        XCTAssertEqual(try launchCount(fixture), 3)
    }

    @MainActor
    func testReportsRepeatedTimeoutAfterOneRestart() async throws {
        let fixture = try makeEngine(responses: "  *) : ;;")
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let engine = makeStockfish(fixture)
        defer { engine.close() }
        let failed = expectation(description: "Both attempts timed out")
        engine.onError = { message in
            XCTAssertTrue(message.contains("did not respond"))
            failed.fulfill()
        }
        engine.analyze(SearchRequest(id: UUID(), base: .initial, moves: []))

        await fulfillment(of: [failed], timeout: 5)
        XCTAssertEqual(try launchCount(fixture), 2)
    }

    @MainActor
    func testSwitchingLevelDuringSearchOnlyPublishesTheNewFinalMove() async throws {
        let fixture = try makeEngine(responses: """
          uci) echo uciok ;;
          isready) echo readyok ;;
          'setoption name Skill Level value '*) skill="${command##* }" ;;
          'setoption name UCI_LimitStrength value '*) limited="${command##* }" ;;
          'go movetime 250')
            if [ "$limited:$skill" = 'false:0' ]; then
              echo 'info depth 8 score cp 20 pv e2e4'
              echo 'info depth 9 score cp -10 pv d2d4 d7d5'
              echo 'bestmove d2d4'
              played_lower=true
            fi ;;
          'go movetime 2500')
            if [ "$limited:$skill" = 'false:20' ]; then
              echo 'info depth 8 score cp 30 pv e2e4'
              if [ "$played_lower" = true ]; then echo 'bestmove e2e4'; fi
            fi ;;
          stop)
            echo 'info depth 12 score cp 20 pv g1f3'
            echo 'bestmove g1f3' ;;
        """)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let engine = makeStockfish(fixture)
        defer { engine.close() }

        let original = SearchRequest(id: UUID(), base: .initial, moves: [])
        let lower = SearchRequest(id: UUID(), base: .initial, moves: [],
                                  level: try XCTUnwrap(PlayLevel(rawValue: 0)))
        let restored = SearchRequest(id: UUID(), base: .initial, moves: [])
        let finishedLower = expectation(description: "The lower level completed on the same board")
        let finishedRestored = expectation(description: "The unrestricted level was restored")
        var switched = false
        engine.onLine = { id, _ in
            if id == original.id, !switched {
                switched = true
                engine.analyze(lower)
            } else {
                XCTAssertEqual(id, restored.id, "A superseded or limited search published an interim move")
            }
        }
        engine.onBestMove = { id, move, result in
            if id == lower.id {
                XCTAssertEqual(move?.uci, "d2d4")
                XCTAssertEqual(result?.score, .centipawns(-10))
                XCTAssertEqual(result?.line.last?.uci, "d7d5")
                finishedLower.fulfill()
                engine.analyze(restored)
            } else {
                XCTAssertEqual(id, restored.id)
                XCTAssertEqual(move?.uci, "e2e4")
                finishedRestored.fulfill()
            }
        }
        engine.onError = { message in XCTFail(message) }
        engine.analyze(original)
        await fulfillment(of: [finishedLower, finishedRestored], timeout: 5, enforceOrder: true)
        XCTAssertEqual(try launchCount(fixture), 1)
    }

    @MainActor
    func testRealEngineReplacesInFlightAnalysis() async throws {
        let path = ProcessInfo.processInfo.environment["POGNALI_TEST_STOCKFISH"]
        guard let path, FileManager.default.isExecutableFile(atPath: path) else {
            throw XCTSkip("Build the app or point POGNALI_TEST_STOCKFISH to Stockfish 19")
        }
        let engine = Stockfish(executable: URL(fileURLWithPath: path))
        defer { engine.close() }

        let white = try XCTUnwrap(Move(uci: "e2e4"))
        let black = try XCTUnwrap(Move(uci: "e7e5"))
        let afterWhite = try XCTUnwrap(Position.initial.playing(white))
        let afterBlack = try XCTUnwrap(afterWhite.playing(black))
        let first = SearchRequest(id: UUID(), base: afterWhite, moves: [])
        let second = SearchRequest(id: UUID(), base: afterWhite, moves: [black])
        let finished = expectation(description: "Stockfish completed the second position")
        var requestedSecond = false

        engine.onLine = { id, output in
            guard let suggestion = output.line.first else { return }
            if id == first.id {
                XCTAssertFalse(requestedSecond, "An old position published after it was replaced")
                XCTAssertNotNil(afterWhite.playing(suggestion))
                requestedSecond = true
                engine.analyze(second)
            } else if id == second.id {
                XCTAssertNotNil(afterBlack.playing(suggestion))
            } else {
                XCTFail("Unexpected position ID")
            }
        }
        engine.onBestMove = { id, move, _ in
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

    @MainActor
    func testRealEngineAnalyzesAtNativeSkillLevels() async throws {
        let path = ProcessInfo.processInfo.environment["POGNALI_TEST_STOCKFISH"]
        guard let path, FileManager.default.isExecutableFile(atPath: path) else {
            throw XCTSkip("Build the app or point POGNALI_TEST_STOCKFISH to Stockfish 19")
        }
        let engine = Stockfish(executable: URL(fileURLWithPath: path))
        defer { engine.close() }

        let lower = SearchRequest(id: UUID(), base: .initial, moves: [],
                                  level: try XCTUnwrap(PlayLevel(rawValue: 0)))
        let higher = SearchRequest(id: UUID(), base: .initial, moves: [],
                                   level: try XCTUnwrap(PlayLevel(rawValue: 19)))
        let finishedLow = expectation(description: "Stockfish finished skill level 0")
        let finishedHigh = expectation(description: "Stockfish finished skill level 19")
        engine.onLine = { _, _ in XCTFail("Limited searches must wait for bestmove") }
        engine.onBestMove = { id, move, result in
            XCTAssertNotNil(move.flatMap { Position.initial.playing($0) })
            XCTAssertEqual(result?.line.first, move)
            XCTAssertNotNil(result?.score)
            if id == lower.id {
                finishedLow.fulfill()
                engine.analyze(higher)
            } else {
                XCTAssertEqual(id, higher.id)
                finishedHigh.fulfill()
            }
        }
        engine.onError = { message in XCTFail(message) }
        engine.analyze(lower)
        await fulfillment(of: [finishedLow, finishedHigh], timeout: 10, enforceOrder: true)
    }

    @MainActor
    private func makeStockfish(_ executable: URL) -> Stockfish {
        Stockfish(executable: executable, timeouts: .init(startup: .milliseconds(400),
                                                         stop: .milliseconds(400), search: .seconds(2)))
    }

    @MainActor
    func testLevelFiveHintCannotReplaceFullStrengthMateScore() async throws {
        let fixture = try makeEngine(responses: """
          uci) echo uciok ;;
          isready) echo readyok ;;
          'setoption name Skill Level value '*) skill="${command##* }" ;;
          'go movetime 2500')
            [ "$skill" = 20 ] || exit 1
            echo 'info depth 3 score mate 1 pv g4g7'
            echo 'bestmove g4g7' ;;
          'go movetime 500')
            [ "$skill" = 5 ] || exit 1
            echo 'info depth 12 score cp 5 pv f6f7'
            echo 'bestmove f6f7' ;;
        """)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let analysis = GameAnalysis(executable: fixture)
        defer { analysis.close() }
        let mate = expectation(description: "Full strength mate")
        let hint = expectation(description: "Level five move")
        let position = try XCTUnwrap(Position(fen: "8/7k/5K2/8/6Q1/8/8/8 w - - 0 1"))
        let request = SearchRequest(id: UUID(), base: position, moves: [], level: try XCTUnwrap(PlayLevel(rawValue: 5)))
        var seen = false
        analysis.onScore = { id, score in
            XCTAssertEqual(id, request.id)
            XCTAssertEqual(score, .mate(1))
            if !seen { seen = true; mate.fulfill() }
        }
        analysis.onLine = { _, _ in XCTFail("Evaluation moves must not reach the overlay") }
        analysis.onBestMove = { id, move, _ in
            XCTAssertEqual(id, request.id)
            XCTAssertEqual(move?.uci, "f6f7")
            hint.fulfill()
        }
        analysis.analyze(request)
        await fulfillment(of: [mate, hint], timeout: 5)
    }

    @MainActor
    func testRealFullStrengthEvaluationTracksMateAcrossMoves() async throws {
        guard let path = ProcessInfo.processInfo.environment["POGNALI_TEST_STOCKFISH"] else {
            throw XCTSkip("Set POGNALI_TEST_STOCKFISH to Stockfish 19")
        }
        let analysis = GameAnalysis(executable: URL(fileURLWithPath: path))
        defer { analysis.close() }
        let base = try XCTUnwrap(Position(fen: "7k/8/5K2/5Q2/8/8/8/8 w - - 0 1"))
        let moves = try ["f5g4", "h8h7"].map { try XCTUnwrap(Move(uci: $0[...])) }
        let level = try XCTUnwrap(PlayLevel(rawValue: 5))
        analysis.onError = { XCTFail($0) }
        analysis.onEvaluationError = { XCTFail($0) }
        for (index, distance) in [2, -1, 1].enumerated() {
            let id = UUID()
            let evaluated = expectation(description: "Mate at ply \(index)")
            var found = false
            let start = ContinuousClock.now
            analysis.onScore = { search, score in
                XCTAssertEqual(search, id)
                if !found, score == .mate(distance) {
                    print("Mate at ply \(index) after \(start.duration(to: .now))")
                    found = true
                    evaluated.fulfill()
                }
            }
            analysis.analyze(SearchRequest(id: id, base: base, moves: Array(moves.prefix(index)), level: level))
            await fulfillment(of: [evaluated], timeout: 5)
        }
    }

    private func makeEngine(responses: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let executable = directory.appendingPathComponent("engine")
        do {
            try """
            #!/bin/sh
            printf 'launch\\n' >> "$0.launches"
            launch=$(wc -l < "$0.launches")
            while IFS= read -r command; do
              case "$command" in
            \(responses)
              esac
            done

            """.write(to: executable, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            return executable
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private func launchCount(_ executable: URL) throws -> Int {
        let log = try String(contentsOf: executable.appendingPathExtension("launches"), encoding: .utf8)
        return log.split(whereSeparator: \.isNewline).count
    }
}
