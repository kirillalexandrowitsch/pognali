import ChessCore
import CoreGraphics
import Foundation

struct BoardFrameRecognition {
    struct Result {
        let geometry: BoardGeometry
        let board: ObservedBoard?
    }

    private let vision = BoardVision()
    private var lastImageID: UUID?
    private var lastManualRect: CGRect?
    private var cached: (raster: Raster, result: Result)?

    mutating func read(_ image: CGImage, id: UUID? = nil, manual: CGRect?) -> Result? {
        if let id, id == lastImageID, manual == lastManualRect { return cached?.result }
        if manual != lastManualRect { cached = nil }
        lastImageID = id
        lastManualRect = manual
        guard let raster = Raster(image: image) else {
            cached = nil
            return nil
        }

        var tracked: BoardGeometry?
        if let cached, cached.raster.width == raster.width, cached.raster.height == raster.height {
            let geometry = cached.result.geometry
            if raster.hasSamePixels(as: cached.raster, in: geometry.rect.insetBy(dx: -4, dy: -4)) {
                return cached.result
            }
            if manual == nil { tracked = vision.verifyBoard(geometry, in: raster) }
        }

        guard let geometry = tracked ?? vision.findBoard(in: raster, manual: manual) else {
            cached = nil
            return nil
        }
        let result = Result(geometry: geometry, board: vision.recognize(in: raster, geometry: geometry))
        cached = (raster, result)
        return result
    }
}
