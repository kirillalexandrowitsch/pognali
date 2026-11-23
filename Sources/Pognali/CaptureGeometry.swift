import CoreGraphics

enum CaptureGeometry {
    static func normalize(_ rect: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(x: (rect.minX - bounds.minX) / bounds.width,
               y: (rect.minY - bounds.minY) / bounds.height,
               width: rect.width / bounds.width, height: rect.height / bounds.height)
    }

    static func project(_ rect: CGRect, into bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX + rect.minX * bounds.width, y: bounds.minY + rect.minY * bounds.height,
               width: rect.width * bounds.width, height: rect.height * bounds.height)
    }
}

struct WindowFrameGeometry: Sendable {
    let crop: CGRect
    let contentInRaster: CGRect
    let screenRect: CGRect?
    let contentScale: CGFloat

    init(imageSize: CGSize, contentRect: CGRect?, backingScale: CGFloat,
         screenRect: CGRect?, contentScale: CGFloat) {
        let imageBounds = CGRect(origin: .zero, size: imageSize)
        let content = contentRect?.applying(CGAffineTransform(scaleX: backingScale, y: backingScale)) ?? imageBounds
        // Keep the fractional content bounds when the crop is aligned to whole pixels.
        crop = content.integral.intersection(imageBounds)
        contentInRaster = content.offsetBy(dx: -crop.minX, dy: -crop.minY)
        self.screenRect = screenRect
        self.contentScale = contentScale
    }

    func screenBounds(for windowBounds: CGRect) -> CGRect? {
        guard let screenRect else { return windowBounds }
        return windowBounds.contains(screenRect) ? screenRect : nil
    }

    func coverageMargin(in screenBounds: CGRect) -> CGSize {
        guard contentScale > 0, contentScale < 1 else { return .zero }
        // When the stream shrinks, one sample can straddle a visible tile edge.
        return CGSize(width: screenBounds.width / contentInRaster.width,
                      height: screenBounds.height / contentInRaster.height)
    }
}
