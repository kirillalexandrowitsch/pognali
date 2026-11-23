struct PieceProfile {
    let piece: Piece
    let projections: [Double]

    private init(_ fen: Character, _ shape: String) {
        piece = Piece(fen: fen)!
        projections = shape.compactMap(\.hexDigitValue).map { Double($0) / 15 }
    }

    // Row and column densities plus coarse region counts for the supported Neo pieces.
    // These are numeric measurements, not piece artwork.
    static let profiles: [PieceProfile] = [
        PieceProfile("p", "00144453479000137bb721000110088008801aa1"),
        PieceProfile("n", "0157998779900148babba50005303ff12af31aa3"),
        PieceProfile("b", "0324568768900028acaa710004300c900ed03aa1"),
        PieceProfile("r", "0068766669900018bbbb810004400ee00dd01aa2"),
        PieceProfile("q", "0458a99878900258dbad862006608aa81ff21aa2"),
        PieceProfile("k", "1348cb9b899003798dd8984005507dd75dd62aa2"),
        PieceProfile("P", "00144443479000137ba721000110088008801aa1"),
        PieceProfile("N", "0157998679900148babba50005303ff12af21aa3"),
        PieceProfile("B", "0324568758900028ab99710004300b900ed03aa1"),
        PieceProfile("R", "0068766669900018bbbb810004400ee00dc02aa2"),
        PieceProfile("Q", "0468999878900258cbac962007708ba71ff21aa3"),
        PieceProfile("K", "1346cb9b889003798dd8973005507cc75dd51aa2")
    ]

    private static let whiteProfiles = profiles.filter { $0.piece.side == .white }
    private static let blackProfiles = profiles.filter { $0.piece.side == .black }

    static func classify(_ features: PieceFeatures) -> (piece: Piece?, uncertain: Bool) {
        if features.coverage < 0.075 { return (nil, false) }
        let profiles = features.whiteFraction > 0.24 ? whiteProfiles : blackProfiles
        var best: Piece?
        var bestDistance = Double.infinity
        var runnerUp = Double.infinity
        for profile in profiles {
            let distance = zip(profile.projections, features.projections).reduce(0.0) {
                $0 + abs($1.0 - $1.1)
            } / Double(features.projections.count)
            if distance < bestDistance {
                runnerUp = bestDistance
                bestDistance = distance
                best = profile.piece
            } else {
                runnerUp = min(runnerUp, distance)
            }
        }
        guard bestDistance <= 0.16, runnerUp - bestDistance >= 0.007 else { return (nil, true) }
        return (best, false)
    }
}
