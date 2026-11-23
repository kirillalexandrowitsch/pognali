public struct PositionTracker {
    public private(set) var base: Position?
    public private(set) var position: Position?
    public private(set) var moves = [Move]()
    public private(set) var recoveredFromBoard = false
    private var unresolved: ObservedBoard?
    private var turnNeedsConfirmation = false

    public init() {}

    public mutating func reset(to position: Position? = nil) {
        base = position
        self.position = position
        moves.removeAll()
        recoveredFromBoard = false
        turnNeedsConfirmation = false
        unresolved = nil
    }

    public func shouldRecheckTurn(_ hint: Side?) -> Bool {
        turnNeedsConfirmation && moves.isEmpty && hint != nil && hint != position?.turn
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
        var candidates: [(Move, Position)] = []
        var single: (Move, Position)?
        _ = position.anyLegalMove { move, next in
            if matches(next) {
                single = (move, next)
                return true
            }
            candidates.append((move, next))
            return false
        }
        if let (move, next) = single {
            if base == nil { reset(to: .initial) }
            self.position = next
            moves.append(move)
            return next
        }

        // A fast bot reply can land between two captured frames.
        var match: (first: Move, second: Move, result: Position)?
        var ambiguousHistory = false
        for (first, next) in candidates {
            var differences = 0
            for (known, observed) in zip(next.board, board) where known != observed {
                differences += 1
                if differences > 4 { break }
            }
            guard (2...4).contains(differences) else { continue }
            let conflictingPosition = next.anyLegalMove { second, result in
                guard matches(result) else { return false }
                if let match {
                    if match.result != result { return true }
                    ambiguousHistory = true
                } else {
                    match = (first, second, result)
                }
                return false
            }
            if conflictingPosition { return nil }
        }
        guard let match else {
            guard matches(.initial) else { return nil }
            reset(to: .initial)
            return self.position
        }
        if ambiguousHistory {
            let recovered = recoveredFromBoard
            reset(to: match.result)
            recoveredFromBoard = recovered
            return match.result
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
            let board = observation.position(bottom: side)
            // A snapshot can have been taken before the highlight caught up.
            if position?.board == board, shouldRecheckTurn(observation.turnHint),
               let corrected = observation.highlightedPosition(board: board, bottom: side) {
                recover(to: corrected)
                return side
            }
            if observe(board) != nil {
                unresolved = nil
                return side
            }
        }

        for side in orientations {
            if let unresolved, let recovered = Self.bridge(from: unresolved, to: observation, bottom: side) {
                self = recovered
                return side
            }
            let candidates = observation.snapshotPositions(bottom: side)
            if candidates.count == 1, let position = candidates.first {
                recover(to: position)
                return side
            }
        }
        unresolved = observation
        return nil
    }

    private mutating func recover(to position: Position) {
        reset(to: position)
        recoveredFromBoard = true
        turnNeedsConfirmation = true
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
            if candidate.observe(board) != nil { matches.append(candidate) }
        }
        if matches.count > 1, let last = observed.lastMove(bottom: bottom) {
            matches = matches.filter { $0.moves.last?.from == last.from && $0.moves.last?.to == last.to }
        }
        guard matches.count == 1, var match = matches.first else { return nil }
        match.recoveredFromBoard = true
        return match
    }
}

private extension ObservedBoard {
    func snapshotPositions(bottom: Side) -> [Position] {
        let board = position(bottom: bottom)
        if let position = highlightedPosition(board: board, bottom: bottom) { return [position] }
        return [Side.white, .black].compactMap { Position(board: board, turn: $0) }
    }

    func highlightedPosition(board: [Piece?], bottom: Side) -> Position? {
        guard let last = lastMove(bottom: bottom) else { return nil }
        let mover = last.piece.side
        let doublePush = last.piece.kind == .pawn &&
            abs(last.to.rank - last.from.rank) == 2 && last.from.file == last.to.file
        let enPassant = doublePush ? last.from.offset(0, mover.direction) : nil
        guard let position = Position(board: board, turn: mover.opposite, enPassant: enPassant),
              position.canFollowHighlightedMove(from: last.from, to: last.to) else { return nil }
        return position
    }
}
