import Foundation

public struct EngineOutput: Equatable, Sendable {
    public enum Score: Equatable, Sendable {
        case centipawns(Int)
        case mate(Int)
        private static let displayLocale = Locale(identifier: "ru_RU")

        public func display(for turn: Side) -> String {
            switch self {
            case .centipawns(let value):
                let whiteScore = turn == .white ? Double(value) : -Double(value)
                return String(format: "%+.2f", locale: Self.displayLocale, whiteScore / 100)
            case .mate(let moves):
                let sign = (moves >= 0) == (turn == .white) ? "+" : "−"
                return "\(sign)M\(moves.magnitude)"
            }
        }
    }

    public let depth: Int
    public let score: Score?
    public let line: [Move]

    public init?(info: String) {
        let tokens = info.split(separator: " ")
        guard tokens.first == "info", let pv = tokens.firstIndex(of: "pv"),
              let depthIndex = tokens.firstIndex(of: "depth"), depthIndex + 1 < pv,
              let depth = Int(tokens[depthIndex + 1]), depth > 0 else { return nil }
        if let multipv = tokens.firstIndex(of: "multipv"),
           multipv + 1 < pv, tokens[multipv + 1] != "1" { return nil }

        var line: [Move] = []
        for token in tokens.dropFirst(pv + 1).prefix(10) {
            guard let move = Move(uci: token) else { break }
            line.append(move)
        }
        guard !line.isEmpty else { return nil }
        var score: Score?
        if let scoreIndex = tokens.firstIndex(of: "score"), scoreIndex + 2 < pv,
           let value = Int(tokens[scoreIndex + 2]) {
            if tokens[scoreIndex + 1] == "cp" { score = .centipawns(value) }
            if tokens[scoreIndex + 1] == "mate" { score = .mate(value) }
        }
        self.depth = depth
        self.score = score
        self.line = line
    }
}
