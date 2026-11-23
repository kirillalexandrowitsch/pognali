import ChessCore
import CoreGraphics
import ScreenCaptureKit
import OSLog

struct ScreenRegion: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let normalized: CGRect
    var coverageMargin: CGSize = .zero
}

struct ScreenReading: Sendable {
    let region: ScreenRegion
    let board: ObservedBoard?
    let window: DesktopWindow
    let sample: CaptureSample
}

actor ScreenCapture {
    private var windowRecognition = BoardFrameRecognition()
    private var displayRecognition = BoardFrameRecognition()
    private var recognizedStreamID: UUID?
    private var recognizedDisplayID: CGDirectDisplayID?
    private let logger = Logger(subsystem: "io.github.kirillalexandrowitsch.pognali", category: "recognition")
    private var lastWindowReading = ""
    private var sources: SCShareableContent?
    private var expires = Date.distantPast
    private let longEdge = 1600.0

    func read(preferred: CGDirectDisplayID?, manual: ScreenRegion?,
              desktop: DesktopVisibility) async throws -> ScreenReading? {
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
                guard let reading = try await read(display: display, excluding: excluded, manual: manual,
                                                   desktop: desktop) else {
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

    func read(shared frame: SharedWindowFrame, manual: ScreenRegion?, desktop: DesktopVisibility) -> ScreenReading? {
        guard let window = desktop.visibleWindow(id: frame.windowID) else {
            let listed = desktop.windows.contains { $0.id == frame.windowID }
            noteWindowReading(listed ? "Selected window is in the background" : "Selected window is not on screen")
            return nil
        }
        guard let windowRect = frame.geometry.screenBounds(for: window.bounds) else {
            noteWindowReading("Selected window and captured frame geometry do not match")
            return nil
        }
        let imageRect = frame.geometry.contentInRaster
        let manualRect = manual.map {
            let onScreen = CaptureGeometry.project($0.normalized, into: CGDisplayBounds($0.displayID))
            return CaptureGeometry.project(CaptureGeometry.normalize(onScreen, in: windowRect), into: imageRect)
        }
        if recognizedStreamID != frame.streamID {
            windowRecognition = BoardFrameRecognition()
            recognizedStreamID = frame.streamID
        }
        guard let result = windowRecognition.read(frame.image, id: frame.imageID, manual: manualRect) else {
            noteWindowReading("No board grid in window frame \(frame.image.width)x\(frame.image.height)")
            return nil
        }
        let onScreen = CaptureGeometry.project(CaptureGeometry.normalize(result.geometry.rect, in: imageRect),
                                               into: windowRect)
        guard desktop.visibleWindow(containing: onScreen, matching: window.id) != nil else {
            noteWindowReading("Selected window is covered at the board")
            return nil
        }
        var count: UInt32 = 0
        guard CGGetDisplaysWithRect(onScreen, 0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetDisplaysWithRect(onScreen, count, &displays, &count) == .success,
              let displayID = displays.prefix(Int(count)).first(where: {
                  CGDisplayBounds($0).insetBy(dx: -2, dy: -2).contains(onScreen)
              }) else {
            noteWindowReading("Board grid is outside a single display")
            return nil
        }
        let region = ScreenRegion(displayID: displayID,
                                  normalized: CaptureGeometry.normalize(onScreen, in: CGDisplayBounds(displayID)),
                                  coverageMargin: frame.geometry.coverageMargin(in: windowRect))
        let board = result.board
        noteWindowReading(board == nil ? "Board grid found; pieces are uncertain" : "Board and pieces recognized")
        return ScreenReading(region: region, board: board, window: window, sample: frame.sample)
    }

    private func noteWindowReading(_ message: String) {
        guard message != lastWindowReading else { return }
        lastWindowReading = message
        logger.info("\(message, privacy: .public)")
    }

    private func availableSources() async throws -> SCShareableContent {
        if let sources, Date() < expires { return sources }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        sources = content
        expires = Date().addingTimeInterval(3)
        return content
    }

    private func read(display: SCDisplay, excluding apps: [SCRunningApplication],
                      manual: ScreenRegion?, desktop: DesktopVisibility) async throws -> ScreenReading? {
        let filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let scale = Double(filter.pointPixelScale) * min(1, longEdge / Double(max(display.width, display.height)))
        config.width = max(1, Int((Double(display.width) * scale).rounded()))
        config.height = max(1, Int((Double(display.height) * scale).rounded()))
        config.captureResolution = .best
        config.showsCursor = false
        config.capturesAudio = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let sample = CaptureSample()
        let width = Double(image.width), height = Double(image.height)
        let bounds = manual?.normalized
        let manualRect = bounds.map { CGRect(x: $0.minX * width, y: $0.minY * height,
                                             width: $0.width * width, height: $0.height * height) }
        if recognizedDisplayID != display.displayID {
            displayRecognition = BoardFrameRecognition()
            recognizedDisplayID = display.displayID
        }
        guard let result = displayRecognition.read(image, manual: manualRect) else { return nil }
        let rect = result.geometry.rect
        let normalized = CGRect(x: rect.minX / width, y: rect.minY / height,
                                width: rect.width / width, height: rect.height / height)
        let onScreen = CaptureGeometry.project(normalized, into: CGDisplayBounds(display.displayID))
        guard let window = desktop.visibleWindow(containing: onScreen) else { return nil }
        return ScreenReading(region: ScreenRegion(displayID: display.displayID, normalized: normalized),
                             board: result.board, window: window, sample: sample)
    }
}
