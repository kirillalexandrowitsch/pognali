import ChessCore

struct PlayLevel: RawRepresentable, Equatable, Sendable {
    static let highest = PlayLevel(band: 29)
    static let all = (0...highest.rawValue).map(PlayLevel.init(band:))

    let rawValue: Int

    init?(rawValue: Int) {
        guard (0...Self.highest.rawValue).contains(rawValue) else { return nil }
        self.init(band: rawValue)
    }

    private init(band: Int) { rawValue = band }

    var title: String {
        let lower = rawValue * 100
        return self == .highest ? "\(lower)+" : "\(lower)–\(lower + 100)"
    }

    var uciElo: Int? {
        self == .highest ? nil : max(1320, rawValue * 100 + 50)
    }

    var mistakeChance: Double? {
        guard rawValue < Self.mistakeChances.count else { return nil }
        return Self.mistakeChances[rawValue]
    }

    // Estimated from self-play anchored to Stockfish 19 at UCI_Elo 1320.
    // The bands are approximate and depend on the opponent and time control.
    private static let mistakeChances = [0.98, 0.86, 0.73, 0.59, 0.51, 0.44, 0.37,
                                         0.28, 0.22, 0.16, 0.105, 0.084, 0.051]
}
