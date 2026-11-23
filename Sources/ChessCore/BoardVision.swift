import CoreGraphics

public struct Raster: Sendable {
    public let width: Int
    public let height: Int
    private let pixels: [UInt8]

    public init?(image: CGImage) {
        width = image.width
        height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height,
                                     bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                     bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                                CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self),
                                           count: width * height * 4))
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
        // Chess.com's last-move overlays over light and dark tiles.
        if r >= 224, g >= 223, (85...172).contains(b), abs(r - g) < 22 { return 1 }
        if (156...218).contains(r), (175...224).contains(g), (30...112).contains(b),
           (7...48).contains(g - r) { return 2 }
        return 0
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
    private let cells: [Piece?]

    public init(geometry: BoardGeometry, cells: [Piece?]) {
        precondition(cells.count == 64)
        self.geometry = geometry
        self.cells = cells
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
        return best?.0
    }

    public func recognize(in raster: Raster, geometry: BoardGeometry) -> ObservedBoard? {
        var cells = [Piece?]()
        var uncertain = 0
        for row in 0..<8 {
            for column in 0..<8 {
                let features = raster.pieceFeatures(in: geometry.cell(column: column, row: row))
                let result = PieceProfile.classify(features)
                cells.append(result.piece)
                if result.uncertain { uncertain += 1 }
            }
        }
        guard uncertain == 0 else { return nil }
        for side in [Side.white, .black] {
            let pieces = cells.compactMap { $0 }.filter { $0.side == side }
            guard pieces.count <= 16, pieces.filter({ $0.kind == .king }).count == 1,
                  pieces.filter({ $0.kind == .pawn }).count <= 8 else { return nil }
        }
        return ObservedBoard(geometry: geometry, cells: cells)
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
