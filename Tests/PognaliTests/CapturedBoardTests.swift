import ChessCore
import CoreGraphics
import ImageIO
@testable import Pognali
import XCTest

final class CapturedBoardTests: XCTestCase {
    func testCroppedTrackingMatchesFullRecognitionForMovesAndRelocation() throws {
        let start = try frame("start")
        let afterReply = try frame("after-e4-e5")
        let flipped = try frame("after-e4-e5-flipped")
        var tracked = BoardFrameRecognition()
        for (board, x, shade) in [(start, 72, 0.1), (start, 72, 0.2), (afterReply, 72, 0.1),
                                  (afterReply, 73, 0.1), (afterReply, 218, 0.1), (flipped, 218, 0.1)] {
            let context = try XCTUnwrap(CGContext(data: nil, width: 1200, height: 900, bitsPerComponent: 8,
                                                 bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(red: shade, green: 0.1, blue: 0.1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            context.draw(board, in: CGRect(x: x, y: 45, width: board.width, height: board.height))
            let image = try XCTUnwrap(context.makeImage())
            var fresh = BoardFrameRecognition()
            let expected = try XCTUnwrap(fresh.read(image, manual: nil)?.board)
            let actual = try XCTUnwrap(tracked.read(image, id: UUID(), manual: nil)?.board)
            XCTAssertEqual(actual.geometry.rect.minX, expected.geometry.rect.minX, accuracy: 1)
            XCTAssertEqual(actual.geometry.rect.minY, expected.geometry.rect.minY, accuracy: 1)
            XCTAssertEqual(actual.geometry.rect.width, expected.geometry.rect.width, accuracy: 1)
            XCTAssertEqual(actual.position(bottom: .white), expected.position(bottom: .white))
            XCTAssertEqual(actual.turnHint, expected.turnHint)
            XCTAssertEqual(actual.labeledBottom, expected.labeledBottom)
        }
    }

    func testIdleDoesNotReviveInvalidatedFrame() throws {
        let image = try frame("start")
        let initial = CaptureSample(capturedAt: .now.advanced(by: .milliseconds(-50)))
        var history = WindowFrameHistory()
        let continuityID = history.continuityID
        history.frame = SharedWindowFrame(image: image, windowID: 1,
                                          geometry: WindowFrameGeometry(imageSize: CGSize(width: image.width,
                                                                                          height: image.height),
                                                                        contentRect: nil, backingScale: 1,
                                                                        screenRect: nil, contentScale: 1),
                                          streamID: UUID(), continuityID: continuityID, imageID: initial.id,
                                          sample: initial)
        let idle = CaptureSample()
        XCTAssertTrue(history.repeatImage(at: idle))
        XCTAssertEqual(history.frame?.imageID, initial.id)
        XCTAssertEqual(history.frame?.sample, idle)
        XCTAssertTrue(history.invalidate())
        XCTAssertFalse(history.repeatImage(at: CaptureSample()))
        XCTAssertNil(history.frame)
        XCTAssertNotEqual(history.continuityID, continuityID)
    }

    func testTracksTwoMissedPliesThenFollowsAFlippedAndResizedBoard() throws {
        let start = try frame("start")
        let afterReply = try frame("after-e4-e5")
        let flipped = try frame("after-e4-e5-flipped")
        XCTAssertNotEqual(afterReply.width, flipped.width)

        var recognition = BoardFrameRecognition()
        var session = BoardSession()
        session.useWindow(.init(id: 1, owner: 10))
        let first = try read(start, with: &recognition)
        XCTAssertEqual(first.labeledBottom, .white)
        XCTAssertNil(first.turnHint)
        XCTAssertEqual(session.resolve(first), .initial)

        // The intermediate frame after e4 is deliberately absent.
        let e4 = try XCTUnwrap(Move(uci: "e2e4"))
        let e5 = try XCTUnwrap(Move(uci: "e7e5"))
        let expected = try XCTUnwrap(Position.initial.playing(e4)?.playing(e5))
        let second = try read(afterReply, with: &recognition)
        XCTAssertEqual(second.turnHint, .white)
        XCTAssertEqual(session.resolve(second), expected)
        XCTAssertEqual(session.tracker.moves, [e4, e5])

        let third = try read(flipped, with: &recognition)
        XCTAssertEqual(third.labeledBottom, .black)
        XCTAssertEqual(third.turnHint, .white)
        XCTAssertEqual(session.resolve(third), expected)
        XCTAssertEqual(session.bottom, .black)
        XCTAssertEqual(session.tracker.moves, [e4, e5])
    }

    private func read(_ image: CGImage, with recognition: inout BoardFrameRecognition) throws -> ObservedBoard {
        let result = try XCTUnwrap(recognition.read(image, manual: nil))
        XCTAssertEqual(result.geometry.rect.minX, 7, accuracy: 1)
        XCTAssertEqual(result.geometry.rect.minY, 11, accuracy: 1)
        XCTAssertEqual(result.geometry.rect.width, Double(image.width - 19), accuracy: 1)
        return try XCTUnwrap(result.board)
    }

    private func frame(_ name: String) throws -> CGImage {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Fixtures"))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width + 19, height: image.height + 24,
                                             bitsPerComponent: 8, bytesPerRow: 0,
                                             space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.draw(image, in: CGRect(x: 7, y: 13, width: image.width, height: image.height))
        return try XCTUnwrap(context.makeImage())
    }
}
