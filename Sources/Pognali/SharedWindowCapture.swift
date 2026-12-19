import AppKit
import ChessCore
import CoreImage
import CoreMedia
import OSLog
import ScreenCaptureKit

struct SharedWindowFrame: Sendable {
    let image: CGImage
    let windowID: CGWindowID
    let geometry: WindowFrameGeometry
    let streamID: UUID
    let continuityID: UUID
    let imageID: UUID
    let sample: CaptureSample
}

@MainActor
final class SharedWindowCapture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate {
    private let picker = SCContentSharingPicker.shared
    private var registered = false
    private var stream: SCStream?
    private var output: WindowFrameOutput?
    private var selectionPaused = false
    private var starting = false
    private var selectionGeneration = 0
    var onUpdate: () -> Void = {}

    private(set) var isPreparing = false
    private(set) var message: String?
    var hasSource: Bool { stream != nil }
    var frame: SharedWindowFrame? {
        guard !selectionPaused, let frame = output?.latest(), frame.sample.isFresh else { return nil }
        return frame
    }

    func trackBoard(_ area: CGRect?, in frame: SharedWindowFrame) {
        guard output?.streamID == frame.streamID else { return }
        output?.track(area, imageID: frame.imageID)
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
        selectionGeneration &+= 1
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
        selectionGeneration &+= 1
        stopCurrentStream()
        starting = false
        isPreparing = false
        selectionPaused = false
        if registered {
            picker.remove(self)
            picker.isActive = false
            registered = false
        }
    }

    @available(macOS 15.2, *)
    private func start(using filter: SCContentFilter, updating existing: SCStream?) async {
        guard registered, existing === stream else { return }
        guard filter.style == .window, let window = filter.includedWindows.first,
              filter.includedWindows.count == 1 else {
            completeSelection("Choose one browser window")
            return
        }
        let contentSize = filter.contentRect.size
        guard CaptureGeometry.isUsable(filter.contentRect), CaptureGeometry.isUsable(window.frame) else {
            completeSelection("The window closed. Choose it again.")
            return
        }
        // The filter size can be fractional. Rounding down by a pixel rescales the entire image.
        let size = CGSize(width: max(contentSize.width, window.frame.width),
                          height: max(contentSize.height, window.frame.height))
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale) * min(1, 1600 / max(size.width, size.height))
        let width = (size.width * scale).rounded(.up)
        let height = (size.height * scale).rounded(.up)
        guard width >= 1, height >= 1, width <= 8192, height <= 8192,
              Raster.supportsImage(width: Int(width), height: Int(height)) else {
            completeSelection("This window size is unsupported")
            return
        }
        config.width = Int(width)
        config.height = Int(height)
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: 12)
        config.queueDepth = 3
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true

        selectionGeneration &+= 1
        let generation = selectionGeneration
        starting = true
        selectionPaused = true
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
            guard selectionGeneration == generation, output === next else { return }
            Diagnostics.capture.info("Started window capture")
            completeSelection(nil)
        } catch {
            guard selectionGeneration == generation else { return }
            stopCurrentStream()
            Diagnostics.capture.error("Could not start window capture: \((error as NSError).code, privacy: .public)")
            completeSelection("Could not capture the window. Choose it again.")
        }
    }

    private func completeSelection(_ message: String?) {
        self.message = message
        starting = false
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
        Task { @MainActor [weak self] in
            guard let self, self.isPreparing, !self.starting, self.stream === stream else { return }
            self.completeSelection(nil)
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                          didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor [weak self] in
            if #available(macOS 15.2, *) { await self?.start(using: filter, updating: stream) }
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.isPreparing, !self.starting else { return }
            self.completeSelection("Could not open the window picker. Try again.")
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.selectionGeneration &+= 1
            self.stream = nil
            self.output = nil
            self.completeSelection("Window sharing ended")
        }
    }
}

struct WindowFrameHistory {
    var frame: SharedWindowFrame?
    private(set) var continuityID = UUID()

    mutating func invalidate() -> Bool {
        let hadFrame = frame != nil
        frame = nil
        if hadFrame { continuityID = UUID() }
        return hadFrame
    }

    mutating func repeatImage(at sample: CaptureSample) -> Bool {
        guard let frame else { return false }
        let needsWake = frame.imageID == frame.sample.id || !frame.sample.isFresh
        self.frame = SharedWindowFrame(image: frame.image, windowID: frame.windowID, geometry: frame.geometry,
                                       streamID: frame.streamID, continuityID: frame.continuityID,
                                       imageID: frame.imageID, sample: sample)
        return needsWake
    }
}

private final class WindowFrameOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private struct BoardPixels {
        let area: CGRect
        let attachments: NSDictionary?
        let bytes: Data

        init?(buffer: CVPixelBuffer, area: CGRect) {
            guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
                  CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
            let stride = CVPixelBufferGetBytesPerRow(buffer)
            let rowBytes = Int(area.width) * 4
            let x = Int(area.minX) * 4, y = Int(area.minY)
            guard (x + rowBytes) <= stride else { return nil }
            var bytes = Data(count: rowBytes * Int(area.height))
            bytes.withUnsafeMutableBytes { destination in
                guard let destination = destination.baseAddress else { return }
                for row in 0..<Int(area.height) {
                    destination.advanced(by: row * rowBytes)
                        .copyMemory(from: base.advanced(by: (y + row) * stride + x), byteCount: rowBytes)
                }
            }
            self.area = area
            self.attachments = CVBufferCopyAttachments(buffer, .shouldPropagate) as NSDictionary?
            self.bytes = bytes
        }

        func matches(_ other: BoardPixels) -> Bool {
            area == other.area && attachments == other.attachments && bytes == other.bytes
        }
    }

    let queue = DispatchQueue(label: "io.github.kirillalexandrowitsch.pognali.shared-window")
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private var history = WindowFrameHistory()
    private var tracking: (area: CGRect, imageID: UUID)?
    // Sample callbacks are serialized on queue.
    private var previousPixels: BoardPixels?
    private var lastDisplayTime: UInt64 = 0
    private let windowID: CGWindowID
    let streamID = UUID()
    private let onUpdate: @Sendable (UUID) -> Void

    init(windowID: CGWindowID, onUpdate: @escaping @Sendable (UUID) -> Void) {
        self.windowID = windowID
        self.onUpdate = onUpdate
    }

    func latest() -> SharedWindowFrame? {
        lock.withLock { history.frame }
    }

    func track(_ area: CGRect?, imageID: UUID) {
        lock.withLock {
            guard history.frame?.imageID == imageID else { return }
            tracking = area.map { ($0.insetBy(dx: -4, dy: -4).integral, imageID) }
        }
    }

    private func invalidate(_ reason: StaticString) {
        previousPixels = nil
        let hadFrame = lock.withLock {
            tracking = nil
            return history.invalidate()
        }
        if hadFrame {
            Diagnostics.capture.debug("Invalidated window frame: \(String(describing: reason), privacy: .public)")
            onUpdate(streamID)
        }
    }

    private func repeatImage(at sample: CaptureSample) {
        if lock.withLock({ history.repeatImage(at: sample) }) { onUpdate(streamID) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let interval = Diagnostics.performance.beginInterval("Window frame")
        defer { Diagnostics.performance.endInterval("Window frame", interval) }
        guard sample.isValid,
              let attachments = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                                 as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = attachments[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else {
            invalidate("missing frame metadata")
            return
        }
        let evidence: CaptureSample
        if let displayTime = attachments[.displayTime] as? UInt64, displayTime > 0 {
            guard displayTime > lastDisplayTime else { return }
            lastDisplayTime = displayTime
            let now = CMClockGetTime(CMClockGetHostTimeClock())
            let age = CMTimeSubtract(now, CMClockMakeHostTimeFromSystemUnits(displayTime)).seconds
            guard age.isFinite, (-0.05..<2).contains(age) else {
                invalidate("stale frame timestamp")
                return
            }
            evidence = CaptureSample(capturedAt: .now.advanced(by: .seconds(-max(0, age))))
        } else {
            evidence = CaptureSample()
        }
        if status == .idle {
            repeatImage(at: evidence)
            return
        }
        guard status == .complete || status == .started else {
            invalidate("capture status")
            return
        }
        guard let buffer = sample.imageBuffer,
              Raster.supportsImage(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)) else {
            invalidate("invalid image buffer")
            return
        }
        func rect(_ key: SCStreamFrameInfo) -> CGRect? {
            guard let data = attachments[key] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: data as CFDictionary),
                  CaptureGeometry.isUsable(rect) else { return nil }
            return rect
        }
        let backingScale = attachments[.scaleFactor] as? CGFloat ?? 0
        let surfaceSize = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        let contentScale = attachments[.contentScale] as? CGFloat ?? 1
        guard backingScale.isFinite, (0...4).contains(backingScale),
              contentScale.isFinite, contentScale > 0,
              attachments[.screenRect] == nil || rect(.screenRect) != nil,
              attachments[.contentRect] == nil || rect(.contentRect) != nil else {
            invalidate("invalid frame geometry")
            return
        }
        let geometry = WindowFrameGeometry(imageSize: surfaceSize,
                                           contentRect: backingScale > 0 ? rect(.contentRect) : nil,
                                           backingScale: backingScale,
                                           screenRect: rect(.screenRect),
                                           contentScale: contentScale)
        let crop = geometry.crop
        guard CaptureGeometry.isUsable(crop), CaptureGeometry.isUsable(geometry.contentInRaster) else {
            invalidate("invalid crop")
            return
        }
        let area = lock.withLock { () -> CGRect? in
            guard let tracking, let frame = history.frame, tracking.imageID == frame.imageID,
                  frame.geometry == geometry else { return nil }
            let rasterBounds = CGRect(origin: .zero, size: crop.size)
            let clipped = tracking.area.intersection(rasterBounds)
            return CaptureGeometry.isUsable(clipped) ? clipped : nil
        }
        let pixels = area.flatMap {
            BoardPixels(buffer: buffer, area: $0.offsetBy(dx: crop.minX, dy: crop.minY))
        }
        let dirty = (attachments[.dirtyRects] as? [NSValue])?.map(\.rectValue) ?? []
        if status == .complete, let area, let pixels, let previousPixels,
           geometry.isOutsideChanges(area, dirtyRects: dirty), pixels.matches(previousPixels) {
            repeatImage(at: evidence)
            return
        }
        let image = CIImage(cvPixelBuffer: buffer)
        let imageCrop = CGRect(x: crop.minX, y: surfaceSize.height - crop.maxY,
                               width: crop.width, height: crop.height)
        guard let captured = context.createCGImage(image, from: imageCrop) else {
            invalidate("image conversion failed")
            return
        }
        previousPixels = pixels
        lock.withLock {
            history.frame = SharedWindowFrame(image: captured, windowID: windowID, geometry: geometry,
                                              streamID: streamID, continuityID: history.continuityID,
                                              imageID: evidence.id, sample: evidence)
        }
        onUpdate(streamID)
    }
}
