import CoreGraphics
import Darwin

public struct Raster: Sendable {
    public let width: Int
    public let height: Int
    private let pixels: [UInt8]

    public init?(image: CGImage) {
        width = image.width
        height = image.height
        let width = image.width, height = image.height
        guard Self.supportsImage(width: width, height: height) else { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                                     CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        pixels = buffer
    }

    public static func supportsImage(width: Int, height: Int) -> Bool {
        (1...8192).contains(width) && (1...8192).contains(height) && width * height <= 32 * 1024 * 1024
    }

    public func hasSamePixels(as previous: Raster, in area: CGRect) -> Bool {
        guard width == previous.width, height == previous.height else { return false }
        let bounds = area.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !bounds.isEmpty else { return false }
        let firstColumn = Int(bounds.minX) * 4
        let rowBytes = Int(bounds.width) * 4
        let stride = width * 4
        return pixels.withUnsafeBufferPointer { current in
            previous.pixels.withUnsafeBufferPointer { prior in
                guard let current = current.baseAddress, let prior = prior.baseAddress else { return false }
                return (Int(bounds.minY)..<Int(bounds.maxY)).allSatisfy { row in
                    let offset = row * stride + firstColumn
                    return memcmp(current + offset, prior + offset, rowBytes) == 0
                }
            }
        }
    }

    private func color(_ x: Int, _ y: Int) -> (Int, Int, Int) {
        let offset = (y * width + x) * 4
        return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
    }

    func tileColor(_ x: Int, _ y: Int) -> UInt8 {
        let (r, g, b) = color(x, y)
        if (219...252).contains(r), (220...253).contains(g), (190...223).contains(b),
           g - b >= 17, abs(r - g) <= 13 { return 1 }
        if (99...137).contains(r), (132...168).contains(g), (64...107).contains(b),
           g - r >= 18, r - b >= 17 { return 2 }
        return highlightedColor(r, g, b)
    }

    private func highlightedColor(_ r: Int, _ g: Int, _ b: Int) -> UInt8 {
        // Chess.com's last-move overlays over light and dark tiles.
        if r >= 224, g >= 223, (85...172).contains(b), abs(r - g) < 22 { return 1 }
        if (156...218).contains(r), (175...224).contains(g), (30...112).contains(b),
           (7...48).contains(g - r) { return 2 }
        return 0
    }

    func isHighlighted(_ rect: CGRect, expected: UInt8) -> Bool {
        // The piece can cover the middle of a highlighted square at capture scale.
        // Sample inside the four edges, away from the rank and file labels.
        func matches(_ x: Double, _ y: Double) -> Bool {
            let px = min(width - 1, max(0, Int(rect.minX + x * rect.width)))
            let py = min(height - 1, max(0, Int(rect.minY + y * rect.height)))
            let (r, g, b) = color(px, py)
            return highlightedColor(r, g, b) == expected
        }
        let votes = [0.26, 0.50, 0.74].reduce(0) { count, offset in
            count + [matches(offset, 0.09), matches(offset, 0.91),
                     matches(0.09, offset), matches(0.91, offset)].filter { $0 }.count
        }
        return votes >= 6
    }

    func cornerRank(in rect: CGRect, foreground: UInt8) -> Int? {
        // Chess.com draws the rank number in the opposite square color,
        // tucked above and to the left of the piece artwork.
        let left = max(0, Int(rect.minX + rect.width * 0.035))
        let right = min(width, Int(rect.minX + rect.width * 0.23))
        let top = max(0, Int(rect.minY + rect.height * 0.075))
        let bottom = min(height, Int(rect.minY + rect.height * 0.33))
        guard left < right, top < bottom else { return nil }
        let rows = (top..<bottom).map { y in
            (left..<right).map { tileColor($0, y) == foreground }
        }
        guard let start = rows.firstIndex(where: { $0.contains(true) }),
              let end = rows.lastIndex(where: { $0.contains(true) }), end - start >= 5,
              start > 0, end < rows.count - 1 else { return nil }

        let strokes = rows[start...end].map { row -> (width: Int, hole: Bool) in
            guard let first = row.firstIndex(of: true), let last = row.lastIndex(of: true) else { return (0, false) }
            return (last - first + 1, row[first...last].contains(false))
        }
        let middle = strokes.count / 2
        let upperHole = strokes[..<middle].contains { $0.hole }
        let lowerHole = strokes[middle...].contains { $0.hole }
        if upperHole && lowerHole { return 8 }
        if !upperHole, !lowerHole, strokes.allSatisfy({ $0.width > 0 && $0.width * 5 <= strokes.count * 3 }),
           strokes.suffix(3).allSatisfy({ $0.width <= strokes[middle].width + 1 }) { return 1 }
        return nil
    }

    func pieceFeatures(in rect: CGRect) -> PieceFeatures {
        let grid = 24
        let bandCount = 12
        let blocks = 4
        var rows = [Int](repeating: 0, count: bandCount)
        var columns = rows
        var regions = [Int](repeating: 0, count: blocks * blocks)
        var ink = 0
        var whiteInk = 0

        for y in 0..<grid {
            for x in 0..<grid {
                let px = min(width - 1, max(0, Int(rect.minX + (0.03 + 0.94 * (Double(x) + 0.5) / Double(grid)) * rect.width)))
                let py = min(height - 1, max(0, Int(rect.minY + (0.03 + 0.94 * (Double(y) + 0.5) / Double(grid)) * rect.height)))
                let (r, g, b) = color(px, py)
                let lightest = max(r, g, b)
                let darkest = min(r, g, b)
                guard lightest - darkest <= 21, (lightest <= 156 || darkest >= 177) else { continue }
                if darkest >= 177 { whiteInk += 1 }
                ink += 1
                rows[y / 2] += 1
                columns[x / 2] += 1
                regions[(y / 6) * blocks + x / 6] += 1
            }
        }

        return PieceFeatures(
            projections: rows.map { Double($0) / 48 } + columns.map { Double($0) / 48 } +
                         regions.map { Double($0) / 36 },
            coverage: Double(ink) / Double(grid * grid),
            whiteFraction: ink > 0 ? Double(whiteInk) / Double(ink) : 0
        )
    }
}

struct PieceFeatures {
    let projections: [Double]
    let coverage: Double
    let whiteFraction: Double
}

public struct BoardGeometry: Equatable, Sendable {
    public let rect: CGRect

    public init(rect: CGRect) { self.rect = rect }

    public func cell(column: Int, row: Int) -> CGRect {
        let width = rect.width / 8, height = rect.height / 8
        return CGRect(x: rect.minX + Double(column) * width, y: rect.minY + Double(row) * height,
                      width: width, height: height)
    }

    public func cell(square: Square, bottom: Side) -> CGRect {
        let column = bottom == .white ? square.file : 7 - square.file
        let row = bottom == .white ? 7 - square.rank : square.rank
        return cell(column: column, row: row)
    }
}

public struct ObservedBoard: Sendable {
    public let geometry: BoardGeometry
    fileprivate let cells: [Piece?]
    fileprivate let highlighted: [Int]
    public let labeledBottom: Side?

    public init(geometry: BoardGeometry, cells: [Piece?], highlighted: [Int] = [], labeledBottom: Side? = nil) {
        precondition(cells.count == 64)
        self.geometry = geometry
        self.cells = cells
        self.highlighted = highlighted
        self.labeledBottom = labeledBottom
    }

    public func position(bottom: Side) -> [Piece?] {
        (0..<64).map { index in
            let screenIndex = bottom == .white ? (7 - index / 8) * 8 + index % 8
                                               : (index / 8) * 8 + (7 - index % 8)
            return cells[screenIndex]
        }
    }

    public var likelyBottom: Side {
        var rowTotals: [Side: Double] = [:]
        var counts: [Side: Double] = [:]
        for (index, piece) in cells.enumerated() {
            if let piece {
                rowTotals[piece.side, default: 0] += Double(index / 8)
                counts[piece.side, default: 0] += 1
            }
        }
        let white = rowTotals[.white, default: 0] / max(1, counts[.white, default: 0])
        let black = rowTotals[.black, default: 0] / max(1, counts[.black, default: 0])
        return white >= black ? .white : .black
    }

    func lastMove(bottom: Side) -> (from: Square, to: Square, piece: Piece)? {
        guard highlighted.count == 2, highlighted.allSatisfy(cells.indices.contains),
              let empty = highlighted.first(where: { cells[$0] == nil }),
              let occupied = highlighted.first(where: { cells[$0] != nil }),
              let piece = cells[occupied] else { return nil }
        func square(_ index: Int) -> Square {
            let normalized = bottom == .white ? index : 63 - index
            return Square(file: normalized % 8, rank: 7 - normalized / 8)!
        }
        return (square(empty), square(occupied), piece)
    }

    public var turnHint: Side? { lastMove(bottom: .white)?.piece.side.opposite }
    public var hasMoveHighlights: Bool { !highlighted.isEmpty }
}

public struct BoardVision: Sendable {
    public init() {}

    public func findBoard(in raster: Raster, manual: CGRect? = nil) -> BoardGeometry? {
        let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        if let manual {
            guard bounds.contains(manual), manual.width >= 160, manual.height >= 160,
                  abs(manual.width - manual.height) < manual.width * 0.13 else { return nil }
            let geometry = BoardGeometry(rect: manual)
            return gridScore(geometry, in: raster) >= 55 ? geometry : nil
        }
        guard raster.width >= 180, raster.height >= 180 else { return nil }
        let horizontal = spans(in: raster, horizontal: true)
        guard !horizontal.isEmpty else { return nil }
        let vertical = spans(in: raster, horizontal: false)

        var best: (BoardGeometry, Double)?
        for x in horizontal {
            for y in vertical where abs(x.cell - y.cell) < x.cell * 0.075 {
                let rect = CGRect(x: x.start, y: y.start, width: x.cell * 8, height: y.cell * 8)
                guard bounds.insetBy(dx: -3, dy: -3).contains(rect) else { continue }
                let geometry = BoardGeometry(rect: rect.intersection(bounds))
                let score = gridScore(geometry, in: raster)
                guard score >= 55 else { continue }
                let rank = Double(score) + min(12, Double(x.votes + y.votes) / 6) + min(8, x.cell / 12)
                if best == nil || rank > best!.1 { best = (geometry, rank) }
            }
        }
        return best.map { geometry, _ in
            BoardGeometry(rect: refineOuterEdges(of: geometry.rect, in: raster) ?? geometry.rect)
        }
    }

    public func verifyBoard(_ previous: BoardGeometry, in raster: Raster) -> BoardGeometry? {
        let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        guard bounds.contains(previous.rect),
              let adjusted = refineOuterEdges(of: previous.rect, in: raster, requireEvidence: true) else { return nil }
        let geometry = BoardGeometry(rect: adjusted)
        return gridScore(geometry, in: raster) >= 55 ? geometry : nil
    }

    private func refineOuterEdges(of rect: CGRect, in raster: Raster, requireEvidence: Bool = false) -> CGRect? {
        // The inner transitions locate the grid. The outer tile edges correct drift from sampling it.
        func edge(near estimate: Double, horizontal: Bool, leading: Bool) -> Double? {
            let length = horizontal ? raster.width : raster.height
            let crossStart = horizontal ? rect.minY : rect.minX
            let crossSize = horizontal ? rect.height : rect.width
            let edgeTile = leading ? 0 : 7
            let center = Int(estimate.rounded())
            let samplesPerCell = 3
            let sampleCount = 8 * samplesPerCell
            var best: Double? = requireEvidence ? nil : estimate
            var bestVotes = sampleCount / 2 - 1

            func tile(_ axis: Int, at cross: Int) -> UInt8 {
                horizontal ? raster.tileColor(axis, cross) : raster.tileColor(cross, axis)
            }

            for offset in [0, -1, 1, -2, 2, -3, 3] {
                let boundary = center + offset
                guard (0...length).contains(boundary), leading ? boundary < length : boundary > 0 else { continue }
                let inner = leading ? boundary : boundary - 1
                let outer = leading ? boundary - 1 : boundary
                let votes = (0..<sampleCount).reduce(0) { count, sample in
                    let cross = Int(crossStart + (Double(sample) + 0.5) * crossSize / Double(sampleCount))
                    let expected = UInt8((sample / samplesPerCell + edgeTile) % 2 + 1)
                    let outsideIsClear = !(0..<length).contains(outer) || tile(outer, at: cross) == 0
                    return count + (tile(inner, at: cross) == expected && outsideIsClear ? 1 : 0)
                }
                if votes > bestVotes {
                    best = Double(boundary)
                    bestVotes = votes
                }
            }
            return best
        }

        guard let left = edge(near: rect.minX, horizontal: true, leading: true),
              let right = edge(near: rect.maxX, horizontal: true, leading: false),
              let top = edge(near: rect.minY, horizontal: false, leading: true),
              let bottom = edge(near: rect.maxY, horizontal: false, leading: false) else { return nil }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func recognize(in raster: Raster, geometry: BoardGeometry, origin: CGPoint = .zero,
                          reusing previous: (raster: Raster, board: ObservedBoard)? = nil) -> ObservedBoard? {
        let reportedGeometry = BoardGeometry(rect: geometry.rect.offsetBy(dx: origin.x, dy: origin.y))
        let previous = previous.flatMap { $0.board.geometry == reportedGeometry ? $0 : nil }
        var cells = [Piece?]()
        cells.reserveCapacity(64)
        var highlighted = [Int]()
        var changedCorner = false
        for row in 0..<8 {
            for column in 0..<8 {
                let cell = geometry.cell(column: column, row: row)
                let index = row * 8 + column
                if let previous, raster.hasSamePixels(as: previous.raster, in: cell) {
                    cells.append(previous.board.cells[index])
                    if previous.board.highlighted.contains(index) { highlighted.append(index) }
                } else {
                    if column == 0 && (row == 0 || row == 7) { changedCorner = true }
                    let result = PieceProfile.classify(raster.pieceFeatures(in: cell))
                    guard !result.uncertain else { return nil }
                    cells.append(result.piece)
                    if raster.isHighlighted(cell, expected: (row + column).isMultiple(of: 2) ? 1 : 2) {
                        highlighted.append(index)
                    }
                }
            }
        }
        for side in [Side.white, .black] {
            let pieces = cells.compactMap { $0 }.filter { $0.side == side }
            guard pieces.count <= 16, pieces.filter({ $0.kind == .king }).count == 1,
                  pieces.filter({ $0.kind == .pawn }).count <= 8 else { return nil }
        }
        let labeledBottom: Side?
        if let previous, !changedCorner {
            labeledBottom = previous.board.labeledBottom
        } else {
            let top = raster.cornerRank(in: geometry.cell(column: 0, row: 0), foreground: 2)
            let bottom = raster.cornerRank(in: geometry.cell(column: 0, row: 7), foreground: 1)
            switch (top, bottom) {
            case (8, 1), (8, nil), (nil, 1): labeledBottom = .white
            case (1, 8), (1, nil), (nil, 8): labeledBottom = .black
            default: labeledBottom = nil
            }
        }
        return ObservedBoard(geometry: reportedGeometry, cells: cells, highlighted: highlighted, labeledBottom: labeledBottom)
    }

    private struct AxisSpan {
        var start: Double
        var cell: Double
        var votes: Int
    }

    private func spans(in raster: Raster, horizontal: Bool) -> [AxisSpan] {
        let length = horizontal ? raster.width : raster.height
        let crossLength = horizontal ? raster.height : raster.width
        let step = max(1, length / 900)
        var groups = [AxisSpan]()

        func accept(_ start: Int, _ end: Int, _ transitions: [Int]) {
            guard transitions.count == 7, let first = transitions.first, let last = transitions.last else { return }
            let cell = Double(last - first) / 6
            guard cell >= 23, abs(Double(first - start) - cell) < cell * 0.20,
                  abs(Double(end + step - last) - cell) < cell * 0.20 else { return }
            for (offset, edge) in transitions.enumerated() {
                if abs(Double(edge - first) - Double(offset) * cell) > max(3, cell * 0.045) { return }
            }
            let origin = Double(first) - cell - Double(step - 1) / 2
            if let index = groups.firstIndex(where: { abs($0.start - origin) < 6 && abs($0.cell - cell) < 1.5 }) {
                let count = Double(groups[index].votes)
                groups[index].start = (groups[index].start * count + origin) / (count + 1)
                groups[index].cell = (groups[index].cell * count + cell) / (count + 1)
                groups[index].votes += 1
            } else {
                groups.append(AxisSpan(start: origin, cell: cell, votes: 1))
            }
        }

        for cross in stride(from: 1, to: crossLength, by: max(2, crossLength / 350)) {
            var color: UInt8 = 0
            var start = 0
            var lastKnown = 0
            var transitions = [Int]()
            for axis in stride(from: 0, to: length, by: step) {
                let value = horizontal ? raster.tileColor(axis, cross) : raster.tileColor(cross, axis)
                if value == 0 {
                    if color != 0, axis - lastKnown > max(5, step * 3) {
                        accept(start, lastKnown, transitions)
                        color = 0
                        transitions.removeAll(keepingCapacity: true)
                    }
                    continue
                }
                if color == 0 {
                    start = axis
                } else if color != value {
                    transitions.append(axis)
                }
                color = value
                lastKnown = axis
            }
            if color != 0 { accept(start, lastKnown, transitions) }
        }
        return Array(groups.sorted { $0.votes > $1.votes }.prefix(8))
    }

    private func gridScore(_ geometry: BoardGeometry, in raster: Raster) -> Int {
        var score = 0
        for row in 0..<8 {
            for column in 0..<8 {
                let rect = geometry.cell(column: column, row: row)
                let expected: UInt8 = (row + column).isMultiple(of: 2) ? 1 : 2
                let samples = [(0.15, 0.20), (0.84, 0.17), (0.12, 0.57), (0.88, 0.57),
                               (0.14, 0.89), (0.87, 0.88), (0.51, 0.56)]
                let votes = samples.reduce(0) { count, sample in
                    let x = min(raster.width - 1, max(0, Int(rect.minX + rect.width * sample.0)))
                    let y = min(raster.height - 1, max(0, Int(rect.minY + rect.height * sample.1)))
                    return count + (raster.tileColor(x, y) == expected ? 1 : 0)
                }
                if votes >= 2 { score += 1 }
            }
        }
        return score
    }
}
