import ChessCore
import Foundation

/// Only the hint engine can publish moves. At level 20 its analysis also feeds the bar.
@MainActor
final class GameAnalysis {
    private let hints: Stockfish
    private let evaluator: Stockfish
    private var request: SearchRequest?
    private var depth = 0
    private var lastScore: EngineOutput.Score?

    var onScore: (UUID, EngineOutput.Score) -> Void = { _, _ in }
    var onLine: (UUID, EngineOutput) -> Void = { _, _ in }
    var onBestMove: (UUID, Move?, EngineOutput?) -> Void = { _, _, _ in }
    var onError: (String) -> Void = { _ in }
    var onEvaluationError: (String) -> Void = { _ in }

    init(executable: URL = Stockfish.bundledExecutable) {
        hints = Stockfish(executable: executable)
        evaluator = Stockfish(executable: executable)
        hints.onLine = { [weak self] id, line in
            guard let self, request?.id == id else { return }
            if request?.level == .highest { publish(id, line) }
            onLine(id, line)
        }
        hints.onBestMove = { [weak self] id, move, line in
            guard let self, request?.id == id else { return }
            if request?.level == .highest, let line { publish(id, line, final: true) }
            onBestMove(id, move, line)
        }
        hints.onError = { [weak self] message in self?.onError(message) }
        evaluator.onLine = { [weak self] id, line in self?.publish(id, line) }
        evaluator.onBestMove = { [weak self] id, _, line in
            if let line { self?.publish(id, line, final: true) }
        }
        evaluator.onError = { [weak self] message in self?.onEvaluationError(message) }
    }

    private func publish(_ id: UUID, _ line: EngineOutput, final: Bool = false) {
        guard id == request?.id, line.depth >= depth, let score = line.score else { return }
        if case .centipawns = score, !final, line.depth < 8 { return }
        depth = line.depth
        guard score != lastScore else { return }
        lastScore = score
        onScore(id, score)
    }

    func analyze(_ request: SearchRequest?, showEvaluation: Bool = true) {
        self.request = request
        depth = 0
        lastScore = nil
        setEvaluationEnabled(showEvaluation)
        hints.analyze(request)
    }

    func setEvaluationEnabled(_ enabled: Bool) {
        if let request, enabled, request.level != .highest {
            depth = 0
            lastScore = nil
            evaluator.analyze(SearchRequest(id: request.id, base: request.base, moves: request.moves))
        } else {
            evaluator.analyze(nil)
        }
    }

    func close() {
        request = nil
        hints.close()
        evaluator.close()
    }
}
