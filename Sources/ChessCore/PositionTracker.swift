public struct PositionTracker {
    public private(set) var base: Position?
    public private(set) var position: Position?
    public private(set) var moves = [Move]()
    public private(set) var recoveredFromBoard = false
    private var unresolved: ObservedBoard?

    public init() {}

    public mutating func reset(to position: Position? = nil) {
        base = position
        self.position = position
        moves.removeAll()
        recoveredFromBoard = false
        unresolved = nil
    }

    public mutating func observe(_ board: [Piece?], turn: Side? = nil) -> Position? {
        let position = self.position ?? .initial
        func matches(_ position: Position) -> Bool {
            position.board == board && (turn == nil || position.turn == turn)
        }
        if matches(position) {
            if base == nil { reset(to: .initial) }
            return position
        }
        let candidates = position.legalMoves().map { ($0, position.applying($0)) }
        if let (move, next) = candidates.first(where: { matches($0.1) }) {
            if base == nil { reset(to: .initial) }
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
                guard matches(result) else { continue }
                if let match, match.result != result { return nil }
                match = (first, second, result)
            }
        }
        guard let match else {
            guard matches(.initial) else { return nil }
            reset(to: .initial)
            return self.position
        }
        if base == nil { reset(to: .initial) }
        self.position = match.result
        moves.append(contentsOf: [match.first, match.second])
        return match.result
    }

    /// Call with a stable observation. Prefer verified moves, then reconstruct
    /// a new analysis position from the board when the previous history no longer fits.
    public mutating func observe(_ observation: ObservedBoard, bottom: Side?) -> Side? {
        let preferred = observation.labeledBottom ?? bottom ?? observation.likelyBottom
        let orientations = observation.labeledBottom == nil ? [preferred, preferred.opposite] : [preferred]
        for side in orientations {
            if observe(observation.position(bottom: side), turn: observation.turnHint) != nil {
                unresolved = nil
                return side
            }
        }

        for side in orientations {
            let candidates = observation.snapshotPositions(bottom: side)
            if candidates.count == 1, let position = candidates.first {
                reset(to: position)
                recoveredFromBoard = true
                return side
            }
            if let unresolved, let recovered = Self.bridge(from: unresolved, to: observation, bottom: side) {
                self = recovered
                return side
            }
        }
        unresolved = observation
        return nil
    }

    private static func bridge(from previous: ObservedBoard, to observed: ObservedBoard,
                               bottom: Side) -> PositionTracker? {
        let board = observed.position(bottom: bottom)
        let previousOptions = previous.snapshotPositions(bottom: previous.labeledBottom ?? bottom)
        guard let previousBoard = previousOptions.first?.board, previousBoard != board else { return nil }
        var matches: [PositionTracker] = []
        for position in previousOptions {
            var candidate = PositionTracker()
            candidate.reset(to: position)
            if candidate.observe(board, turn: observed.turnHint) != nil { matches.append(candidate) }
        }
        guard matches.count == 1, var match = matches.first else { return nil }
        match.recoveredFromBoard = true
        return match
    }
}

private extension ObservedBoard {
    func snapshotPositions(bottom: Side) -> [Position] {
        let board = position(bottom: bottom)
        if let last = lastMove(bottom: bottom) {
            let mover = last.piece.side
            let advance = (last.to.rank - last.from.rank) * mover.direction
            if last.piece.kind == .pawn, !(1...2).contains(advance) { return [] }
            let doublePush = last.piece.kind == .pawn && last.from.file == last.to.file &&
                last.from.rank == mover.homeRank + mover.direction &&
                last.to.rank == last.from.rank + 2 * mover.direction
            let enPassant = doublePush ? last.from.offset(0, mover.direction).flatMap {
                board[$0.index] == nil ? $0 : nil
            } : nil
            if let position = Position(board: board, turn: mover.opposite, enPassant: enPassant) {
                return [position]
            }
        }
        return [Side.white, .black].compactMap { Position(board: board, turn: $0) }
    }
}
