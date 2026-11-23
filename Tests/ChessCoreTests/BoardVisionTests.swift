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

    private func makeRaster(drawBoard: Bool) throws -> Raster {
        let color = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 550, height: 422, bitsPerComponent: 8,
                                             bytesPerRow: 550 * 4, space: color,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 550, height: 422))
        if drawBoard {
            for row in 0..<8 {
                for col in 0..<8 {
                    if (row + col).isMultiple(of: 2) {
                        context.setFillColor(red: 235/255, green: 236/255, blue: 208/255, alpha: 1)
                    } else {
                        context.setFillColor(red: 115/255, green: 149/255, blue: 82/255, alpha: 1)
                    }
                    context.fill(CGRect(x: 107 + col * 42, y: 43 + (7 - row) * 42, width: 42, height: 42))
                }
            }
        }
        let image = try XCTUnwrap(context.makeImage())
        return try XCTUnwrap(Raster(image: image))
    }
}
