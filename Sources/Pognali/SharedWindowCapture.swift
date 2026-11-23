import AppKit
import CoreImage
import CoreMedia
import OSLog
import ScreenCaptureKit

struct SharedWindowFrame: Sendable {
    let image: CGImage
    let windowID: CGWindowID
    let geometry: WindowFrameGeometry
    let streamID: UUID
    let imageID: UUID
    let sample: CaptureSample
}

@MainActor
final class SharedWindowCapture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate {
    private let picker = SCContentSharingPicker.shared
    private let logger = Logger(subsystem: "io.github.kirillalexandrowitsch.pognali", category: "capture")
    private var registered = false
    private var stream: SCStream?
    private var output: WindowFrameOutput?
    private var selectionPaused = false
    var onUpdate: () -> Void = {}

    private(set) var isPreparing = false
    private(set) var message: String?
    var hasSource: Bool { stream != nil }
    var frame: SharedWindowFrame? {
        guard !selectionPaused, let frame = output?.latest(), frame.sample.isFresh else { return nil }
        return frame
    }

    @available(macOS 15.2, *)
    func chooseWindow() {
        guard !isPreparing else { return }
        if !registered {
            picker.add(self)
            registered = true
        }
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        if let identifier = Bundle.main.bundleIdentifier {
            config.excludedBundleIDs = [identifier]
        }
        picker.defaultConfiguration = config
        picker.maximumStreamCount = 1
        picker.isActive = true
        isPreparing = true
        selectionPaused = true
        message = nil
        onUpdate()
        if let stream {
            picker.setConfiguration(config, for: stream)
            picker.present(for: stream, using: .window)
        } else {
            picker.present(using: .window)
        }
    }

    func close() {
        let oldStream = stream
        stream = nil
        output = nil
        isPreparing = false
        selectionPaused = false
        if registered {
            picker.remove(self)
            picker.isActive = false
            registered = false
        }
        if let oldStream { oldStream.stopCapture(completionHandler: nil) }
    }

    @available(macOS 15.2, *)
    private func start(using filter: SCContentFilter, updating existing: SCStream?) async {
        guard registered else { return }
        guard filter.style == .window, let window = filter.includedWindows.first,
              filter.includedWindows.count == 1 else {
            completeSelection("Choose one browser window")
            return
        }
        let contentSize = filter.contentRect.size
        guard contentSize.width > 0, contentSize.height > 0 else {
            completeSelection("The window closed. Choose it again.")
            return
        }
        // The filter size can be fractional. Rounding down by a pixel rescales the entire image.
        let size = CGSize(width: max(contentSize.width, window.frame.width),
                          height: max(contentSize.height, window.frame.height))
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale) * min(1, 1600 / max(size.width, size.height))
        config.width = Int((size.width * scale).rounded(.up))
        config.height = Int((size.height * scale).rounded(.up))
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: 5)
        config.queueDepth = 3
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true

        let next = WindowFrameOutput(windowID: window.windowID) { [weak self] id in
            Task { @MainActor in
                guard let self, self.output?.streamID == id else { return }
                self.onUpdate()
            }
        }
        do {
            if let existing, stream === existing, let output {
                try existing.removeStreamOutput(output, type: .screen)
                try existing.addStreamOutput(next, type: .screen, sampleHandlerQueue: next.queue)
                self.output = next
                try await existing.updateConfiguration(config)
            } else {
                let fresh = SCStream(filter: filter, configuration: config, delegate: self)
                try fresh.addStreamOutput(next, type: .screen, sampleHandlerQueue: next.queue)
                stream = fresh
                output = next
                try await fresh.startCapture()
            }
            guard output === next else { return }
            logger.info("Started user-approved window capture for window ID \(window.windowID, privacy: .public)")
            completeSelection(nil)
        } catch {
            stopCurrentStream()
            logger.error("Could not start window capture: \((error as NSError).code, privacy: .public)")
            completeSelection("Could not capture the window. Choose it again.")
        }
    }

    private func completeSelection(_ message: String?) {
        self.message = message
        isPreparing = false
        selectionPaused = false
        onUpdate()
    }

    private func stopCurrentStream() {
        let oldStream = stream
        stream = nil
        output = nil
        oldStream?.stopCapture(completionHandler: nil)
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor [weak self] in self?.completeSelection(nil) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                          didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor [weak self] in
            if #available(macOS 15.2, *) { await self?.start(using: filter, updating: stream) }
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor [weak self] in
            self?.completeSelection("Could not open the window picker. Try again.")
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.stream = nil
            self.output = nil
            self.completeSelection("Window sharing ended")
        }
    }
}

private final class WindowFrameOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "io.github.kirillalexandrowitsch.pognali.shared-window")
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private var frame: SharedWindowFrame?
    private let windowID: CGWindowID
    let streamID = UUID()
    private let onUpdate: @Sendable (UUID) -> Void

    init(windowID: CGWindowID, onUpdate: @escaping @Sendable (UUID) -> Void) {
        self.windowID = windowID
        self.onUpdate = onUpdate
    }

    func latest() -> SharedWindowFrame? {
        lock.lock()
        defer { lock.unlock() }
        return frame
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let attachments = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                                 as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = attachments[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else { return }
        let evidence = CaptureSample()
        if status == .idle {
            // ScreenCaptureKit has independently confirmed the previous image is unchanged.
            let firstIdle = lock.withLock {
                guard let frame else { return false }
                self.frame = SharedWindowFrame(image: frame.image, windowID: windowID, geometry: frame.geometry,
                                               streamID: streamID, imageID: frame.imageID, sample: evidence)
                return frame.imageID == frame.sample.id
            }
            if firstIdle { onUpdate(streamID) }
            return
        }
        guard status == .complete || status == .started else {
            let hadFrame = lock.withLock {
                let hadFrame = frame != nil
                frame = nil
                return hadFrame
            }
            if hadFrame { onUpdate(streamID) }
            return
        }
        guard let buffer = sample.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        func rect(_ key: SCStreamFrameInfo) -> CGRect? {
            guard let data = attachments[key] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: data as CFDictionary),
                  !rect.isEmpty, !rect.isInfinite else { return nil }
            return rect
        }
        let backingScale = attachments[.scaleFactor] as? CGFloat ?? 0
        let geometry = WindowFrameGeometry(imageSize: image.extent.size,
                                           contentRect: backingScale > 0 ? rect(.contentRect) : nil,
                                           backingScale: backingScale,
                                           screenRect: rect(.screenRect),
                                           contentScale: attachments[.contentScale] as? CGFloat ?? 1)
        let crop = geometry.crop
        let imageCrop = CGRect(x: crop.minX, y: image.extent.height - crop.maxY,
                               width: crop.width, height: crop.height)
        guard !crop.isEmpty, let captured = context.createCGImage(image, from: imageCrop) else { return }
        lock.withLock {
            frame = SharedWindowFrame(image: captured, windowID: windowID, geometry: geometry,
                                      streamID: streamID, imageID: evidence.id, sample: evidence)
        }
        onUpdate(streamID)
    }
}
