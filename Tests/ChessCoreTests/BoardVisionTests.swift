import CoreGraphics
import XCTest
@testable import ChessCore

final class BoardVisionTests: XCTestCase {
    func testFindsOffsetGridAndRejectsSolidImage() throws {
        let board = try makeRaster(drawBoard: true)
        let vision = BoardVision()
        let found = try XCTUnwrap(vision.findBoard(in: board))
        XCTAssertEqual(found.rect.minX, 107, accuracy: 2)
        XCTAssertEqual(found.rect.minY, 43, accuracy: 2)
        XCTAssertEqual(found.rect.width, 336, accuracy: 2)
        XCTAssertEqual(found.rect.height, 336, accuracy: 2)
        XCTAssertNil(vision.findBoard(in: try makeRaster(drawBoard: false)))
    }

    func testMapsCellsForEitherBoardOrientation() throws {
        let e4 = try XCTUnwrap(Square(notation: "e4"))
        let geometry = BoardGeometry(rect: CGRect(x: 0, y: 0, width: 800, height: 800))
        XCTAssertEqual(geometry.cell(square: e4, bottom: .white).origin, CGPoint(x: 400, y: 400))
        XCTAssertEqual(geometry.cell(square: e4, bottom: .black).origin, CGPoint(x: 300, y: 300))
    }

    func testFitsTheOuterEdgesOfAPixelRoundedGrid() throws {
        let board = try makeRaster(drawBoard: true, boardSide: 341)
        let found = try XCTUnwrap(BoardVision().findBoard(in: board))
        XCTAssertEqual(found.rect, CGRect(x: 107, y: 43, width: 341, height: 341))
    }

    func testKnownBoardRectFollowsSmallMovesAndRejectsLargerOnes() throws {
        let vision = BoardVision()
        let original = try makeRaster(drawBoard: true)
        let geometry = try XCTUnwrap(vision.findBoard(in: original))
        let shifted = try makeRaster(drawBoard: true, offsetX: 2)
        XCTAssertEqual(vision.verifyBoard(geometry, in: shifted)?.rect, geometry.rect.offsetBy(dx: 2, dy: 0))
        XCTAssertFalse(original.hasSamePixels(as: shifted, in: geometry.rect))

        let moved = try makeRaster(drawBoard: true, offsetX: 14)
        XCTAssertNil(vision.verifyBoard(geometry, in: moved))
        XCTAssertEqual(vision.findBoard(in: moved)?.rect, geometry.rect.offsetBy(dx: 14, dy: 0))
        XCTAssertTrue(original.hasSamePixels(as: moved, in: CGRect(x: 0, y: 0, width: 90, height: 422)))
    }

    func testDetectsBothLastMoveHighlightColors() throws {
        let marks = [24, 27]
        let raster = try makeRaster(drawBoard: true, highlighted: marks, occluded: 27)
        let found = try XCTUnwrap(BoardVision().findBoard(in: raster))
        let detected = (0..<64).filter { index in
            let column = index % 8, row = index / 8
            return raster.isHighlighted(found.cell(column: column, row: row),
                                        expected: (column + row).isMultiple(of: 2) ? 1 : 2)
        }
        XCTAssertEqual(detected, marks)
    }

    func testReadsTheCornerEightForEitherOrientation() throws {
        for bottom in [Side.white, .black] {
            let raster = try makeRaster(drawBoard: true, eightOn: bottom)
            let found = try XCTUnwrap(BoardVision().findBoard(in: raster))
            let row = bottom == .white ? 0 : 7
            let other = 7 - row
            XCTAssertEqual(raster.cornerRank(in: found.cell(column: 0, row: row),
                                             foreground: row == 0 ? 2 : 1), 8)
            XCTAssertNil(raster.cornerRank(in: found.cell(column: 0, row: other),
                                           foreground: other == 0 ? 2 : 1))
        }
    }

    private func makeRaster(drawBoard: Bool, highlighted: [Int] = [], occluded: Int? = nil,
                            eightOn: Side? = nil, boardSide: Int = 336, offsetX: Int = 0) throws -> Raster {
        let color = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 550, height: 422, bitsPerComponent: 8,
                                             bytesPerRow: 550 * 4, space: color,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 550, height: 422))
        if drawBoard {
            let edges = (0...8).map { Int((Double($0 * boardSide) / 8).rounded()) }
            let bottom = 422 - 43 - boardSide
            for row in 0..<8 {
                for col in 0..<8 {
                    let light = (row + col).isMultiple(of: 2)
                    if highlighted.contains(row * 8 + col) {
                        if light {
                            context.setFillColor(red: 245/255, green: 246/255, blue: 135/255, alpha: 1)
                        } else {
                            context.setFillColor(red: 186/255, green: 203/255, blue: 70/255, alpha: 1)
                        }
                    } else if light {
                        context.setFillColor(red: 235/255, green: 236/255, blue: 208/255, alpha: 1)
                    } else {
                        context.setFillColor(red: 115/255, green: 149/255, blue: 82/255, alpha: 1)
                    }
                    context.fill(CGRect(x: 107 + offsetX + edges[col], y: bottom + edges[7 - row],
                                        width: edges[col + 1] - edges[col], height: edges[8 - row] - edges[7 - row]))
                }
            }
        }
        if let occluded {
            context.setFillColor(red: 0.26, green: 0.26, blue: 0.26, alpha: 1)
            let x = 107 + occluded % 8 * 42
            let y = 43 + (7 - occluded / 8) * 42
            context.fill(CGRect(x: x + 5, y: y + 5, width: 32, height: 32))
        }
        if let eightOn {
            let row = eightOn == .white ? 0 : 7
            let digit = ["01110", "11011", "11011", "01110", "11011", "11011", "01110"]
            if row == 0 {
                context.setFillColor(red: 115/255, green: 149/255, blue: 82/255, alpha: 1)
            } else {
                context.setFillColor(red: 235/255, green: 236/255, blue: 208/255, alpha: 1)
            }
            for (y, line) in digit.enumerated() {
                for (x, pixel) in line.enumerated() where pixel == "1" {
                    context.fill(CGRect(x: 110 + x, y: 43 + (8 - row) * 42 - 6 - y, width: 1, height: 1))
                }
            }
        }
        let image = try XCTUnwrap(context.makeImage())
        return try XCTUnwrap(Raster(image: image))
    }
}
