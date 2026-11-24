struct PlayLevel: RawRepresentable, Equatable, Sendable {
    static let highest = PlayLevel(skill: 20)
    static let all = (0...highest.rawValue).map(PlayLevel.init(skill:))

    let rawValue: Int

    init?(rawValue: Int) {
        guard (0...Self.highest.rawValue).contains(rawValue) else { return nil }
        self.init(skill: rawValue)
    }

    private init(skill: Int) { rawValue = skill }

    var title: String { "Stockfish \(rawValue)" }
}
