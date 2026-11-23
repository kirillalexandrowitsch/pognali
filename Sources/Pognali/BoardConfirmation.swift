import ChessCore
import Foundation

struct CaptureSample: Equatable, Sendable {
    let id = UUID()
    let capturedAt: ContinuousClock.Instant

    init(capturedAt: ContinuousClock.Instant = .now) {
        self.capturedAt = capturedAt
    }

    var isFresh: Bool { capturedAt.duration(to: .now) < .seconds(2) }
}

struct BoardConfirmation {
    private struct Candidate: Equatable {
        let pieces: [Piece?]
        let turn: Side?
        let labeledBottom: Side?
        let hasMoveHighlights: Bool

        init(_ board: ObservedBoard) {
            pieces = board.position(bottom: .white)
            turn = board.turnHint
            labeledBottom = board.labeledBottom
            hasMoveHighlights = board.hasMoveHighlights
        }
    }

    private var lastSample: CaptureSample?
    private var candidate: Candidate?
    private var count = 0
    var awaitingSecondSample: Bool { count == 1 }

    mutating func record(_ board: ObservedBoard, sample: CaptureSample) -> Int? {
        guard sample.isFresh, lastSample.map({ $0.capturedAt < sample.capturedAt }) ?? true else { return nil }
        lastSample = sample
        let next = Candidate(board)
        count = candidate == next ? min(3, count + 1) : 1
        candidate = next
        return count
    }
}
