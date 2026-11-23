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
    var windowBoardArea: CGRect?
}

actor ScreenCapture {
    private var windowRecognition = BoardFrameRecognition()
    private var displayRecognition: [CGDirectDisplayID: BoardFrameRecognition] = [:]
    private var recognizedStreamID: UUID?
    private let logger = Logger(subsystem: "io.github.kirillalexandrowitsch.pognali", category: "recognition")
    private var lastWindowReading = ""
    private var sources: SCShareableContent?
    private var expires: ContinuousClock.Instant?
    private let longEdge = 1600.0

    func read(preferred: CGDirectDisplayID?, manual: ScreenRegion?,
              desktop: DesktopVisibility) async throws -> ScreenReading? {
        if recognizedStreamID != nil {
            windowRecognition = BoardFrameRecognition()
            recognizedStreamID = nil
        }
        let sources = try await availableSources()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excluded = sources.applications.filter { $0.processID == ownPID }
        let preferred = preferred ?? CGMainDisplayID()
        let displays = sources.displays
            .filter { display in
                (manual == nil || display.displayID == manual?.displayID) &&
                    desktop.hasPossibleSource(on: CGDisplayBounds(display.displayID))
            }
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
            } catch is CancellationError {
                throw CancellationError()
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
            displayRecognition.removeAll()
            recognizedStreamID = frame.streamID
        }
        let interval = Diagnostics.performance.beginInterval("Recognize window")
        defer { Diagnostics.performance.endInterval("Recognize window", interval) }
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
        return ScreenReading(region: region, board: board, window: window, sample: frame.sample,
                             windowBoardArea: board.map { _ in result.geometry.rect })
    }

    private func noteWindowReading(_ message: String) {
        guard message != lastWindowReading else { return }
        lastWindowReading = message
        logger.info("\(message, privacy: .public)")
    }

    private func availableSources() async throws -> SCShareableContent {
        if let sources, let expires, .now < expires { return sources }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        sources = content
        expires = .now.advanced(by: .seconds(3))
        let connected = Set(content.displays.map(\.displayID))
        displayRecognition = displayRecognition.filter { connected.contains($0.key) }
        return content
    }

    func reset() {
        windowRecognition = BoardFrameRecognition()
        displayRecognition.removeAll()
        recognizedStreamID = nil
        sources = nil
        expires = nil
    }

    private func read(display: SCDisplay, excluding apps: [SCRunningApplication],
                      manual: ScreenRegion?, desktop: DesktopVisibility) async throws -> ScreenReading? {
        let filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let scale = Double(filter.pointPixelScale) * min(1, longEdge / Double(max(display.width, display.height)))
        let widthInPixels = (Double(display.width) * scale).rounded()
        let heightInPixels = (Double(display.height) * scale).rounded()
        guard (1...8192).contains(widthInPixels), (1...8192).contains(heightInPixels),
              Raster.supportsImage(width: Int(widthInPixels), height: Int(heightInPixels)) else { return nil }
        config.width = Int(widthInPixels)
        config.height = Int(heightInPixels)
        config.captureResolution = .best
        config.showsCursor = false
        config.capturesAudio = false
        let sample = CaptureSample()
        let captureInterval = Diagnostics.performance.beginInterval("Capture display")
        let image = try await {
            defer { Diagnostics.performance.endInterval("Capture display", captureInterval) }
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }()
        try Task.checkCancellation()
        let interval = Diagnostics.performance.beginInterval("Recognize display")
        defer { Diagnostics.performance.endInterval("Recognize display", interval) }
        let width = Double(image.width), height = Double(image.height)
        let bounds = manual?.normalized
        let manualRect = bounds.map { CGRect(x: $0.minX * width, y: $0.minY * height,
                                             width: $0.width * width, height: $0.height * height) }
        let result = displayRecognition[display.displayID, default: BoardFrameRecognition()].read(image, manual: manualRect)
        guard let result else { return nil }
        let rect = result.geometry.rect
        let normalized = CGRect(x: rect.minX / width, y: rect.minY / height,
                                width: rect.width / width, height: rect.height / height)
        let onScreen = CaptureGeometry.project(normalized, into: CGDisplayBounds(display.displayID))
        guard let window = desktop.visibleWindow(containing: onScreen) else { return nil }
        return ScreenReading(region: ScreenRegion(displayID: display.displayID, normalized: normalized),
                             board: result.board, window: window, sample: sample)
    }
}
