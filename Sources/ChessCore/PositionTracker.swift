public struct PositionTracker {
    public private(set) var position: Position?
    public private(set) var moves = [Move]()

    public init() {}

    public mutating func reset(to position: Position? = nil) {
        self.position = position
        moves.removeAll()
    }

    public mutating func observe(_ board: [Piece?]) -> Position? {
        guard let position else {
            return startIfInitial(board)
        }
        if board == position.board { return position }
        let candidates = position.legalMoves().map { ($0, position.applying($0)) }
        if let (move, next) = candidates.first(where: { $0.1.board == board }) {
            self.position = next
            moves.append(move)
            return next
        }

        // A fast bot reply can land between two captured frames.
        var match: (first: Move, second: Move, result: Position)?
        for (first, next) in candidates {
            let differences = zip(next.board, board).filter { $0.0 != $0.1 }.count
            guard (2...4).contains(differences) else { continue }
            for second in next.legalMoves() {
                let result = next.applying(second)
                guard result.board == board else { continue }
                if let match, match.result != result { return nil }
                match = (first, second, result)
            }
        }
        guard let match else { return startIfInitial(board) }
        self.position = match.result
        moves.append(contentsOf: [match.first, match.second])
        return match.result
    }

    private mutating func startIfInitial(_ board: [Piece?]) -> Position? {
        guard board == Position.initial.board else { return nil }
        reset(to: .initial)
        return position
    }
}
