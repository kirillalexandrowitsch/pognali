import ChessCore
import Foundation

struct BoardSession {
    private var window: DesktopWindow.Identity?
    private var streamID: UUID?
    private(set) var tracker = PositionTracker()
    private(set) var bottom: Side?

    mutating func useWindow(_ window: DesktopWindow.Identity, streamID: UUID? = nil) {
        guard self.window != window || self.streamID != streamID else { return }
        self.window = window
        self.streamID = streamID
        tracker.reset()
        bottom = nil
    }

    func orientation(_ board: ObservedBoard) -> Side {
        board.labeledBottom ?? bottom ?? board.likelyBottom
    }

    func newGameOrientation(_ observed: ObservedBoard, preferred: Side, pieces: [Piece?]) -> Side? {
        guard let position = tracker.position, position != .initial, !observed.hasMoveHighlights else { return nil }
        if pieces == Position.initial.board { return preferred }
        if observed.labeledBottom == nil, observed.position(bottom: preferred.opposite) == Position.initial.board {
            return preferred.opposite
        }
        return nil
    }

    mutating func resolve(_ board: ObservedBoard) -> Position? {
        let preferred = orientation(board)
        if let starting = newGameOrientation(board, preferred: preferred, pieces: board.position(bottom: preferred)) {
            tracker.reset(to: .initial)
            bottom = starting
            return .initial
        }
        guard let matched = tracker.observe(board, bottom: bottom) else { return nil }
        bottom = matched
        return tracker.position
    }

    mutating func orient(_ bottom: Side) {
        self.bottom = bottom
    }

    mutating func importPosition(_ position: Position, bottom: Side) {
        tracker.reset(to: position)
        self.bottom = bottom
    }
}
