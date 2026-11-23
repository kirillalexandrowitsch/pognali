import ChessCore
import CoreGraphics
import Foundation

struct BoardFrameRecognition {
    struct Result {
        let geometry: BoardGeometry
        let board: ObservedBoard?
    }

    private struct Cached {
        let frameSize: CGSize
        let area: CGRect
        let raster: Raster
        let result: Result
    }

    private let vision = BoardVision()
    private var lastImageID: UUID?
    private var lastManualRect: CGRect?
    private var lastResult: Result?
    private var cached: Cached?

    mutating func read(_ image: CGImage, id: UUID? = nil, manual: CGRect?) -> Result? {
        if let id, id == lastImageID, manual == lastManualRect { return lastResult }
        if manual != lastManualRect { cached = nil }
        lastImageID = id
        lastManualRect = manual
        let result = readNewImage(image, manual: manual)
        lastResult = result
        return result
    }

    private mutating func readNewImage(_ image: CGImage, manual: CGRect?) -> Result? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let previous = cached.flatMap { $0.frameSize == bounds.size ? $0 : nil }
        if let cached = previous, let imageCrop = image.cropping(to: cached.area), let raster = Raster(image: imageCrop) {
            let origin = cached.area.origin
            let local = BoardGeometry(rect: cached.result.geometry.rect.offsetBy(dx: -origin.x, dy: -origin.y))
            if raster.hasSamePixels(as: cached.raster, in: local.rect.insetBy(dx: -4, dy: -4)) {
                return cached.result
            }
            if let geometry = manual == nil ? vision.verifyBoard(local, in: raster) : vision.findBoard(in: raster, manual: local.rect) {
                let reuse = cached.result.board.map { (raster: cached.raster, board: $0) }
                let result = Result(geometry: BoardGeometry(rect: geometry.rect.offsetBy(dx: origin.x, dy: origin.y)),
                                    board: vision.recognize(in: raster, geometry: geometry, origin: origin, reusing: reuse))
                remember(result, image: image, bounds: bounds, existing: (cached.area, raster))
                return result
            }
        }

        guard let raster = Raster(image: image) else {
            cached = nil
            return nil
        }
        let tracked = manual == nil ? previous.flatMap { vision.verifyBoard($0.result.geometry, in: raster) } : nil
        guard let geometry = tracked ?? vision.findBoard(in: raster, manual: manual) else {
            cached = nil
            return nil
        }
        let result = Result(geometry: geometry, board: vision.recognize(in: raster, geometry: geometry))
        remember(result, image: image, bounds: bounds)
        return result
    }

    private mutating func remember(_ result: Result, image: CGImage, bounds: CGRect,
                                   existing: (area: CGRect, raster: Raster)? = nil) {
        // Cover the pixel comparison and every sample the edge verifier can reach.
        let area = result.geometry.rect.insetBy(dx: -8, dy: -8).integral.intersection(bounds)
        let raster = existing.flatMap { $0.area == area ? $0.raster : nil }
            ?? image.cropping(to: area).flatMap { Raster(image: $0) }
        cached = raster.map { Cached(frameSize: bounds.size, area: area, raster: $0, result: result) }
    }
}
