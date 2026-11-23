import ChessCore
import CoreGraphics
import ScreenCaptureKit

struct ScreenRegion: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let normalized: CGRect
}

struct ScreenReading: Sendable {
    let region: ScreenRegion
    let board: ObservedBoard?
}

actor ScreenCapture {
    private let vision = BoardVision()
    private var sources: SCShareableContent?
    private var expires = Date.distantPast
    private let longEdge = 1600.0

    func read(preferred: CGDirectDisplayID?, manual: ScreenRegion?) async throws -> ScreenReading? {
        let sources = try await availableSources()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excluded = sources.applications.filter { $0.processID == ownPID }
        let preferred = preferred ?? CGMainDisplayID()
        let displays = sources.displays
            .filter { manual == nil || $0.displayID == manual?.displayID }
            .sorted { ($0.displayID == preferred ? 0 : 1, $0.displayID)
                    < ($1.displayID == preferred ? 0 : 1, $1.displayID) }
        var unresolved: ScreenReading?
        var captureError: Error?

        for display in displays {
            try Task.checkCancellation()
            do {
                guard let reading = try await read(display: display, excluding: excluded, manual: manual) else {
                    continue
                }
                if reading.board != nil { return reading }
                if unresolved == nil { unresolved = reading }
            } catch {
                captureError = error
            }
        }
        if let unresolved { return unresolved }
        if let captureError { throw captureError }
        return nil
    }

    private func availableSources() async throws -> SCShareableContent {
        if let sources, Date() < expires { return sources }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        sources = content
        expires = Date().addingTimeInterval(3)
        return content
    }

    private func read(display: SCDisplay, excluding apps: [SCRunningApplication],
                      manual: ScreenRegion?) async throws -> ScreenReading? {
        let config = SCStreamConfiguration()
        let scale = min(1, longEdge / Double(max(display.width, display.height)))
        config.width = max(1, Int((Double(display.width) * scale).rounded()))
        config.height = max(1, Int((Double(display.height) * scale).rounded()))
        config.showsCursor = false
        config.capturesAudio = false
        let filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: [])
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let raster = Raster(image: image) else { return nil }

        let width = Double(raster.width), height = Double(raster.height)
        let bounds = manual?.normalized
        let manualRect = bounds.map { CGRect(x: $0.minX * width, y: $0.minY * height,
                                             width: $0.width * width, height: $0.height * height) }
        guard let geometry = vision.findBoard(in: raster, manual: manualRect) else { return nil }
        let rect = geometry.rect
        let normalized = CGRect(x: rect.minX / width, y: rect.minY / height,
                                width: rect.width / width, height: rect.height / height)
        return ScreenReading(region: ScreenRegion(displayID: display.displayID, normalized: normalized),
                             board: vision.recognize(in: raster, geometry: geometry))
    }
}
