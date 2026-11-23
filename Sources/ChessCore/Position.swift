import Foundation

public enum Side: String, Sendable {
    case white = "w", black = "b"

    public var opposite: Side { self == .white ? .black : .white }
    var direction: Int { self == .white ? 1 : -1 }
    var homeRank: Int { self == .white ? 0 : 7 }
}

public enum PieceKind: Character, CaseIterable, Sendable {
    case pawn = "p", knight = "n", bishop = "b", rook = "r", queen = "q", king = "k"
}

public struct Piece: Equatable, Sendable {
    public let side: Side
    public let kind: PieceKind

    public init(side: Side, kind: PieceKind) {
        self.side = side
        self.kind = kind
    }

    var fen: String {
        side == .white ? String(kind.rawValue).uppercased() : String(kind.rawValue)
    }

    public init?(fen: Character) {
        guard let lower = fen.lowercased().first, let kind = PieceKind(rawValue: lower) else { return nil }
        self.init(side: fen.isUppercase ? .white : .black, kind: kind)
    }
}

public struct Square: Equatable, Sendable {
    public let file: Int
    public let rank: Int

    public init?(file: Int, rank: Int) {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        self.file = file
        self.rank = rank
    }

    public init?(notation: Substring) {
        let bytes = Array(notation.utf8)
        guard bytes.count == 2 else { return nil }
        self.init(file: Int(bytes[0]) - 97, rank: Int(bytes[1]) - 49)
    }

    public var name: String {
        "\(Array("abcdefgh")[file])\(rank + 1)"
    }

    var index: Int { rank * 8 + file }

    func offset(_ file: Int, _ rank: Int) -> Square? {
        Square(file: self.file + file, rank: self.rank + rank)
    }
}

public struct Move: Equatable, Sendable {
    public let from: Square
    public let to: Square
    public let promotion: PieceKind?

    init(from: Square, to: Square, promotion: PieceKind? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }

    public init?(uci: Substring) {
        guard uci.count == 4 || uci.count == 5,
              let from = Square(notation: uci.prefix(2)),
              let to = Square(notation: uci.dropFirst(2).prefix(2)), from != to else { return nil }
        var promotion: PieceKind?
        if uci.count == 5 {
            guard let last = uci.last, let kind = PieceKind(rawValue: last),
                  Self.promotions.contains(kind) else { return nil }
            promotion = kind
        }
        self.init(from: from, to: to, promotion: promotion)
    }

    public var uci: String {
        from.name + to.name + (promotion.map { String($0.rawValue) } ?? "")
    }

    public var display: String {
        "\(from.name) → \(to.name)" + (promotion.map { " = \($0.rawValue.uppercased())" } ?? "")
    }

    static let promotions: [PieceKind] = [.queen, .rook, .bishop, .knight]
}

public struct Position: Equatable, Sendable {
    public static let initial = Position(
        fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    )!

    public private(set) var board: [Piece?]
    public private(set) var turn: Side
    private var castle: Set<Character>
    private var enPassant: Square?
    private var halfmove: Int
    private var fullmove: Int

    public init?(fen: String) {
        guard fen.utf8.prefix(1025).count <= 1024 else { return nil }
        let fields = fen.split(whereSeparator: \.isWhitespace)
        guard fields.count == 6, let turn = Side(rawValue: String(fields[1])),
              let halfmove = Int(fields[4]), halfmove >= 0, halfmove <= 100_000,
              let fullmove = Int(fields[5]), fullmove > 0, fullmove <= 100_000 else { return nil }
        let ranks = fields[0].split(separator: "/", omittingEmptySubsequences: false)
        guard ranks.count == 8 else { return nil }

        var board = [Piece?](repeating: nil, count: 64)
        for (rank, row) in ranks.reversed().enumerated() {
            var file = 0
            for symbol in row {
                if let length = symbol.wholeNumberValue {
                    guard (1...8).contains(length), symbol.isASCII else { return nil }
                    file += length
                    guard file <= 8 else { return nil }
                } else {
                    guard file < 8, symbol.isASCII, let piece = Piece(fen: symbol),
                          piece.kind != .pawn || (1...6).contains(rank) else { return nil }
                    board[rank * 8 + file] = piece
                    file += 1
                }
            }
            guard file == 8 else { return nil }
        }
        let castle = fields[2] == "-" ? [] : Set(fields[2])
        guard castle.isSubset(of: Set("KQkq")),
              fields[2] == "-" || castle.count == fields[2].count else { return nil }
        var enPassant: Square?
        if fields[3] != "-" {
            guard let square = Square(notation: fields[3]),
                  square.rank == (turn == .white ? 5 : 2),
                  board[square.index] == nil,
                  let pawnSquare = square.offset(0, -turn.direction),
                  board[pawnSquare.index] == Piece(side: turn.opposite, kind: .pawn) else { return nil }
            enPassant = square
        }
        self.init(board: board, turn: turn, castle: castle, enPassant: enPassant,
                  halfmove: halfmove, fullmove: fullmove)
    }

    // A snapshot can identify the last double pawn push, but cannot establish
    // castling rights, repetition history, or the real move counter.
    init?(board: [Piece?], turn: Side, castle: Set<Character> = [], enPassant: Square? = nil,
          halfmove: Int = 0, fullmove: Int = 1) {
        guard board.count == 64, board.indices.allSatisfy({
            board[$0]?.kind != .pawn || (1...6).contains($0 / 8)
        }) else { return nil }
        self.board = board
        self.turn = turn
        self.castle = castle
        self.enPassant = enPassant
        self.halfmove = halfmove
        self.fullmove = fullmove

        for side in [Side.white, .black] {
            let pieces = board.compactMap { $0 }.filter { $0.side == side }
            guard pieces.count <= 16, pieces.filter({ $0.kind == .king }).count == 1,
                  pieces.filter({ $0.kind == .pawn }).count <= 8 else { return nil }
            for kingSide in [true, false] where castle.contains(right(for: side, kingSide: kingSide)) {
                let rank = side.homeRank
                guard board[rank * 8 + 4] == Piece(side: side, kind: .king),
                      board[rank * 8 + (kingSide ? 7 : 0)] == Piece(side: side, kind: .rook) else {
                    return nil
                }
            }
        }
        guard !isInCheck(turn.opposite) else { return nil }
    }

    public var fen: String {
        var ranks = [String]()
        for rank in (0..<8).reversed() {
            var row = ""
            var empty = 0
            for piece in board[(rank * 8)..<(rank * 8 + 8)] {
                if let piece {
                    if empty > 0 { row += String(empty); empty = 0 }
                    row += piece.fen
                } else {
                    empty += 1
                }
            }
            if empty > 0 { row += String(empty) }
            ranks.append(row)
        }
        let rights = String("KQkq".filter { castle.contains($0) })
        return "\(ranks.joined(separator: "/")) \(turn.rawValue) \(rights.isEmpty ? "-" : rights) \(enPassant?.name ?? "-") \(halfmove) \(fullmove)"
    }

    public func piece(at square: Square) -> Piece? { board[square.index] }

    public func legalMoves() -> [Move] {
        var moves: [Move] = []
        _ = anyLegalMove { move, _ in
            moves.append(move)
            return false
        }
        return moves
    }

    public var hasLegalMoves: Bool { anyLegalMove { _, _ in true } }

    func anyLegalMove(where matches: (Move, Position) -> Bool) -> Bool {
        for index in board.indices {
            guard let piece = board[index], piece.side == turn,
                  let from = Square(file: index % 8, rank: index / 8) else { continue }
            for move in candidates(from: from, kind: piece.kind) {
                let next = applying(move)
                if !next.isInCheck(turn), matches(move, next) { return true }
            }
        }
        return false
    }

    public func playing(_ move: Move) -> Position? {
        guard let piece = piece(at: move.from), piece.side == turn,
              candidates(from: move.from, kind: piece.kind).contains(move) else { return nil }
        let next = applying(move)
        return next.isInCheck(turn) ? nil : next
    }

    func canFollowHighlightedMove(from: Square, to: Square) -> Bool {
        guard piece(at: from) == nil, let piece = piece(at: to), piece.side == turn.opposite else {
            return false
        }

        var previous = self
        previous.turn = piece.side
        previous.enPassant = nil
        if piece.kind == .king, abs(to.file - from.file) == 2 {
            let kingSide = to.file > from.file
            let rook = Piece(side: piece.side, kind: .rook)
            let corner = piece.side.homeRank * 8 + (kingSide ? 7 : 0)
            let crossing = piece.side.homeRank * 8 + (kingSide ? 5 : 3)
            guard board[corner] == nil, board[crossing] == rook else { return false }
            previous.board[corner] = rook
            previous.board[crossing] = nil
            previous.castle.insert(right(for: piece.side, kingSide: kingSide))
        }

        func replays(as kind: PieceKind, promotion: PieceKind? = nil) -> Bool {
            guard kind != .pawn || (1...6).contains(from.rank) else { return false }
            previous.board[from.index] = Piece(side: piece.side, kind: kind)
            // A diagonal pawn move needs a captured piece on the destination
            // for the replay. Its type is immaterial to the resulting board.
            previous.board[to.index] = kind == .pawn && from.file != to.file
                ? Piece(side: turn, kind: .knight) : nil
            return previous.playing(Move(from: from, to: to, promotion: promotion))?.board == board
        }

        if replays(as: piece.kind) { return true }
        return Move.promotions.contains(piece.kind) && to.rank == piece.side.opposite.homeRank &&
            replays(as: .pawn, promotion: piece.kind)
    }

    public func continuation(_ line: [Move], includeMoveNumbers: Bool = true) -> String {
        var position = self
        var tokens = [String]()
        for (index, move) in line.prefix(5).enumerated() {
            guard let next = position.playing(move), let piece = position.piece(at: move.from) else {
                break
            }
            if includeMoveNumbers {
                if position.turn == .white { tokens.append("\(position.fullmove).") }
                if position.turn == .black && index == 0 { tokens.append("\(position.fullmove)…") }
            }
            tokens.append(position.notation(move, piece: piece, next: next))
            position = next
        }
        return tokens.joined(separator: " ")
    }

    private func notation(_ move: Move, piece: Piece, next: Position) -> String {
        var text = ""
        if piece.kind == .king, abs(move.to.file - move.from.file) == 2 {
            text = move.to.file > move.from.file ? "O-O" : "O-O-O"
        } else {
            let capture = self.piece(at: move.to) != nil ||
                          (piece.kind == .pawn && move.to == enPassant)
            if piece.kind == .pawn {
                if capture { text = String(move.from.name.prefix(1)) }
            } else {
                text = piece.kind.rawValue.uppercased()
                let alternatives = board.indices.compactMap { index -> Square? in
                    guard board[index] == piece, index != move.from.index,
                          let from = Square(file: index % 8, rank: index / 8),
                          playing(Move(from: from, to: move.to)) != nil else { return nil }
                    return from
                }
                if !alternatives.isEmpty {
                    if !alternatives.contains(where: { $0.file == move.from.file }) {
                        text += String(move.from.name.prefix(1))
                    } else if !alternatives.contains(where: { $0.rank == move.from.rank }) {
                        text += String(move.from.rank + 1)
                    } else {
                        text += move.from.name
                    }
                }
            }
            text += (capture ? "x" : "") + move.to.name
            if let promotion = move.promotion { text += "=" + promotion.rawValue.uppercased() }
        }
        if next.isInCheck(next.turn) { text += next.hasLegalMoves ? "+" : "#" }
        return text
    }

    private static let knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let diagonals = [(1, 1), (1, -1), (-1, -1), (-1, 1)]
    private static let axes = [(1, 0), (0, 1), (-1, 0), (0, -1)]

    private func candidates(from: Square, kind: PieceKind) -> [Move] {
        var result = [Move]()
        let foe = turn.opposite

        func append(_ to: Square) {
            guard piece(at: to)?.side != turn, piece(at: to)?.kind != .king else { return }
            if kind == .pawn && (to.rank == 0 || to.rank == 7) {
                result += Move.promotions.map { Move(from: from, to: to, promotion: $0) }
            } else {
                result.append(Move(from: from, to: to))
            }
        }

        if kind == .pawn {
            let direction = turn.direction
            if let next = from.offset(0, direction), piece(at: next) == nil {
                append(next)
                if from.rank == turn.homeRank + direction,
                   let two = next.offset(0, direction), piece(at: two) == nil { append(two) }
            }
            for file in [-1, 1] {
                if let target = from.offset(file, direction),
                   piece(at: target)?.side == foe || target == enPassant { append(target) }
            }
            return result
        }

        if kind == .knight || kind == .king {
            let steps = kind == .knight ? Self.knightSteps : Self.axes + Self.diagonals
            for (file, rank) in steps {
                if let target = from.offset(file, rank) { append(target) }
            }
            if kind == .king, from.file == 4, from.rank == turn.homeRank, !isInCheck(turn) {
                for kingSide in [true, false] where castle.contains(right(for: turn, kingSide: kingSide)) {
                    let step = kingSide ? 1 : -1
                    guard let crossing = from.offset(step, 0), let target = from.offset(step * 2, 0),
                          piece(at: crossing) == nil, piece(at: target) == nil,
                          !isAttacked(crossing, by: foe),
                          kingSide || from.offset(-3, 0).flatMap({ piece(at: $0) }) == nil
                    else { continue }
                    append(target)
                }
            }
            return result
        }

        let rays = kind == .bishop ? Self.diagonals
            : kind == .rook ? Self.axes : Self.axes + Self.diagonals
        for (file, rank) in rays {
            var next = from.offset(file, rank)
            while let target = next {
                append(target)
                if piece(at: target) != nil { break }
                next = target.offset(file, rank)
            }
        }
        return result
    }

    func applying(_ move: Move) -> Position {
        guard let piece = piece(at: move.from) else { return self }
        var next = self
        let isEnPassant = piece.kind == .pawn && move.to == enPassant
        let isCapture = self.piece(at: move.to) != nil || isEnPassant
        next.board[move.from.index] = nil
        next.board[move.to.index] = Piece(side: turn, kind: move.promotion ?? piece.kind)
        next.enPassant = nil

        if piece.kind == .pawn {
            if isEnPassant, let captured = move.to.offset(0, -turn.direction) {
                next.board[captured.index] = nil
            }
            if abs(move.to.rank - move.from.rank) == 2 {
                next.enPassant = move.from.offset(0, turn.direction)
            }
        }

        if piece.kind == .king {
            next.castle.remove(right(for: turn, kingSide: true))
            next.castle.remove(right(for: turn, kingSide: false))
            if abs(move.to.file - move.from.file) == 2 {
                let row = turn.homeRank * 8
                let kingSide = move.to.file > move.from.file
                next.board[row + (kingSide ? 7 : 0)] = nil
                next.board[row + (kingSide ? 5 : 3)] = Piece(side: turn, kind: .rook)
            }
        }
        for side in [Side.white, .black] {
            for kingSide in [true, false] {
                guard let corner = Square(file: kingSide ? 7 : 0, rank: side.homeRank),
                      move.from == corner || move.to == corner else { continue }
                next.castle.remove(right(for: side, kingSide: kingSide))
            }
        }

        next.halfmove = piece.kind == .pawn || isCapture ? 0 : halfmove + 1
        next.fullmove = fullmove + (turn == .black ? 1 : 0)
        next.turn = turn.opposite
        return next
    }

    private func right(for side: Side, kingSide: Bool) -> Character {
        switch (side, kingSide) {
        case (.white, true): "K"
        case (.white, false): "Q"
        case (.black, true): "k"
        case (.black, false): "q"
        }
    }

    private func isInCheck(_ side: Side) -> Bool {
        guard let index = board.firstIndex(of: Piece(side: side, kind: .king)),
              let king = Square(file: index % 8, rank: index / 8) else { return true }
        return isAttacked(king, by: side.opposite)
    }

    private func isAttacked(_ target: Square, by side: Side) -> Bool {
        for file in [-1, 1] {
            if let square = target.offset(file, -side.direction),
               piece(at: square) == Piece(side: side, kind: .pawn) { return true }
        }
        for (file, rank) in Self.knightSteps {
            if let square = target.offset(file, rank),
               piece(at: square) == Piece(side: side, kind: .knight) { return true }
        }
        for (file, rank) in Self.axes + Self.diagonals {
            let slidingPiece: PieceKind = file == 0 || rank == 0 ? .rook : .bishop
            var next = target.offset(file, rank)
            while let square = next {
                if let piece = piece(at: square) {
                    if piece.side == side && (piece.kind == .queen || piece.kind == slidingPiece ||
                        (piece.kind == .king && square == target.offset(file, rank))) { return true }
                    break
                }
                next = square.offset(file, rank)
            }
        }
        return false
    }
}
