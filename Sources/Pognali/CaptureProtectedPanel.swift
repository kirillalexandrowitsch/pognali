import AppKit
import AVFoundation

class CaptureProtectedPanel: NSPanel {
    private var captureMask: WindowCaptureMask?

    func excludeFromScreenCapture() {
        if #available(macOS 27, *) {
            // On macOS 27 the window server excludes the window as a whole,
            // so the panel can keep drawing normally while a stream is active.
            sharingType = .none
            return
        }
        guard let contentView,
              let mask = WindowCaptureMask(contentView: contentView, backgroundColor: backgroundColor) else { return }
        // The visible background now belongs to the masked frame instead of the window.
        isOpaque = false
        backgroundColor = .clear
        captureMask = mask
    }
}

@MainActor
private final class WindowCaptureMask: NSObject {
    private weak var frameView: NSView?
    private let mask = AVSampleBufferDisplayLayer()

    init?(contentView: NSView, backgroundColor: NSColor) {
        guard let sample = Self.opaqueSample else { return nil }
        var frameView = contentView
        while let parent = frameView.superview {
            frameView = parent
        }
        frameView.wantsLayer = true
        guard let layer = frameView.layer else { return nil }
        self.frameView = frameView
        super.init()

        // The frame view includes the title bar and window controls. An opaque video
        // mask leaves them visible locally and disappears with the content in captures.
        layer.backgroundColor = backgroundColor.cgColor
        mask.videoGravity = .resize
        mask.preventsCapture = true
        mask.sampleBufferRenderer.enqueue(sample)
        resizeMask()
        layer.mask = mask
        frameView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(resizeMask),
                                               name: NSView.frameDidChangeNotification, object: frameView)
    }

    @objc private func resizeMask() {
        guard let frameView else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = frameView.bounds
        CATransaction.commit()
    }

    private static let opaqueSample: CMSampleBuffer? = {
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32BGRA, attributes, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer,
              CVPixelBufferLockBaseAddress(pixelBuffer, []) == kCVReturnSuccess else { return nil }
        let address = CVPixelBufferGetBaseAddress(pixelBuffer)
        if let address { memset(address, 255, CVPixelBufferGetDataSize(pixelBuffer)) }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        guard address != nil else { return nil }

        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixelBuffer,
                                                           formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixelBuffer,
                                                       formatDescription: format, sampleTiming: &timing,
                                                       sampleBufferOut: &sample) == noErr,
              let sample,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true)
                  as? [NSMutableDictionary],
              let attachment = attachments.first else { return nil }
        attachment[kCMSampleAttachmentKey_DisplayImmediately] = true
        return sample
    }()
}
