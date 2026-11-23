import AppKit
import CoreImage
import CoreMedia
import OSLog
import ScreenCaptureKit

struct SharedWindowFrame: Sendable {
    let image: CGImage
    let windowID: CGWindowID
}

@MainActor
final class SharedWindowCapture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate {
    private let picker = SCContentSharingPicker.shared
    private let logger = Logger(subsystem: "io.github.kirillalexandrowitsch.pognali", category: "capture")
    private var registered = false
    private var stream: SCStream?
    private var output: WindowFrameOutput?
    private var selectionPaused = false

    private(set) var isPreparing = false
    private(set) var message: String?
    var hasSource: Bool { stream != nil }
    var frame: SharedWindowFrame? { selectionPaused ? nil : output?.latest() }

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
        let size = filter.contentRect.size
        guard size.width > 0, size.height > 0 else {
            completeSelection("The window closed. Choose it again.")
            return
        }
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale) * min(1, 1600 / max(size.width, size.height))
        config.width = Int((size.width * scale).rounded())
        config.height = Int((size.height * scale).rounded())
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: 5)
        config.queueDepth = 3
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true

        let next = WindowFrameOutput(windowID: window.windowID)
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

    init(windowID: CGWindowID) {
        self.windowID = windowID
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
        if status != .complete {
            if status != .idle {
                lock.lock()
                frame = nil
                lock.unlock()
            }
            return
        }
        guard let buffer = sample.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        let covered: CGRect
        if let rectData = attachments[.contentRect] as? NSDictionary,
           let rect = CGRect(dictionaryRepresentation: rectData as CFDictionary),
           let scale = attachments[.scaleFactor] as? CGFloat, scale > 0 {
            covered = CGRect(x: rect.minX * scale, y: image.extent.height - rect.maxY * scale,
                             width: rect.width * scale, height: rect.height * scale)
                .intersection(image.extent)
        } else {
            covered = image.extent
        }
        guard covered.width > 0, covered.height > 0, let captured = context.createCGImage(image, from: covered)
        else { return }
        lock.lock()
        frame = SharedWindowFrame(image: captured, windowID: windowID)
        lock.unlock()
    }
}
