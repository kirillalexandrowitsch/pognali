import AppKit
import ChessCore
import Combine
import OSLog

@MainActor
final class AnalysisCoordinator {
    private struct ActiveSearch {
        let id: UUID
        let position: Position
        let level: PlayLevel
        let window: DesktopWindow.Identity
        let streamID: UUID?
        let continuityID: UUID?
        let observedAt: ContinuousClock.Instant
    }

    private let model: PanelModel
    private let panel: PanelController
    private let capture = ScreenCapture()
    private let sharedWindow = SharedWindowCapture()
    private let overlay = BoardOverlay()
    private let engine = GameAnalysis()
    private var boardSession = BoardSession()
    private var region: ScreenRegion?
    private var sourceWindow: DesktopWindow?
    private var manualRegion: ScreenRegion?
    private var selection: BoardSelection?
    private var lastObserved: ObservedBoard?
    private var lastSample: CaptureSample?
    private var candidateObservedAt: ContinuousClock.Instant?
    private var current: Position?
    private var confirmation = BoardConfirmation()
    private var streamID: UUID?
    private var continuityID: UUID?
    private var checkedImageID: UUID?
    private var captureHadAccess = false
    private var requestedPermission = false
    private var activeSearch: ActiveSearch?
    private var bestMove: Move?
    private var bestDepth = 0
    private var formattedContinuation: (moves: [Move], text: String)?
    private var engineError: String?
    private var loop: Task<Void, Never>?
    private var scanTimer: Task<Void, Never>?
    private var scanUpdates: AsyncStream<Void>.Continuation?
    private var subscriptions = Set<AnyCancellable>()
    private var captureGeneration = 0
    private var hintInterval: OSSignpostIntervalState?

    init(model: PanelModel, panel: PanelController) {
        self.model = model
        self.panel = panel
        model.requestPermission = { [weak self] in self?.requestPermission() }
        model.selectBoard = { [weak self] in self?.selectBoard() }
        model.resumeAutomaticDetection = { [weak self] in self?.setManualRegion(nil) }
        model.pastePosition = { [weak self] in self?.pastePosition() }
        model.$analysisEnabled.dropFirst().sink { [weak self] enabled in
            DispatchQueue.main.async { self?.analysisToggled(enabled) }
        }.store(in: &subscriptions)
        model.$playLevel.removeDuplicates().dropFirst().sink { [weak self] level in
            DispatchQueue.main.async { self?.levelChanged(level) }
        }.store(in: &subscriptions)
        model.$hintStyle.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.showCurrentOverlay() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.desktopChanged() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.desktopChanged() }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.desktopChanged() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if application?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    self?.desktopChanged()
                }
            }
            .store(in: &subscriptions)
        model.$showEvaluation.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if !enabled && model.playLevel != .highest { model.evaluationPending = true }
                engine.setEvaluationEnabled(enabled)
            }
            .store(in: &subscriptions)
        engine.onScore = { [weak self] id, score in
            guard let self, model.analysisEnabled,
                  let position = searchPosition(id), let sourceWindow, isForeground(sourceWindow) else { return }
            let evaluation = PositionEvaluation(score, turn: position.turn)
            if model.evaluation != evaluation { model.evaluation = evaluation }
            if model.evaluationPending { model.evaluationPending = false }
        }
        engine.onEvaluationError = { message in
            Diagnostics.engine.error("Evaluation unavailable: \(message)")
        }
        engine.onLine = { [weak self] id, result in self?.received(id, result) }
        engine.onBestMove = { [weak self] id, move, result in self?.finished(id, move, result) }
        engine.onError = { [weak self] message in self?.engineFailed(message) }
        sharedWindow.onUpdate = { [weak self] in self?.sharedCaptureUpdated() }
    }

    func start() {
        guard loop == nil else { return }
        let (updates, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        scanUpdates = continuation
        loop = Task { [weak self] in
            for await _ in updates {
                guard let self, !Task.isCancelled else { return }
                self.scanTimer?.cancel()
                let interval = await self.scan()
                guard !Task.isCancelled else { return }
                self.scanTimer = Task {
                    try? await Task.sleep(nanoseconds: interval)
                    if !Task.isCancelled { continuation.yield(()) }
                }
            }
        }
        continuation.yield(())
    }

    func close() {
        loop?.cancel()
        loop = nil
        scanTimer?.cancel()
        scanTimer = nil
        scanUpdates?.finish()
        scanUpdates = nil
        selection?.close()
        selection = nil
        sharedWindow.close()
        clearReading()
        Task { await capture.reset() }
        engine.close()
    }

    private func requestPermission() {
        if #available(macOS 15.2, *) {
            model.disclosure = nil
            captureGeneration &+= 1
            clearReading()
            sharedWindow.chooseWindow()
            return
        }
        if !requestedPermission {
            requestedPermission = true
            if CGRequestScreenCaptureAccess() { return }
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func desktopChanged() {
        captureGeneration &+= 1
        clearReading()
        scanUpdates?.yield(())
        if !model.permissionNeeded {
            status("Find the board", "", available: false)
        }
    }

    private func sharedCaptureUpdated() {
        if sharedWindow.frame?.imageID != checkedImageID || confirmation.awaitingSecondSample ||
            sourceWindow == nil || sharedWindow.isPreparing {
            scanUpdates?.yield(())
        }
    }

    private func scan() async -> UInt64 {
        if selection != nil { return 240_000_000 }
        if sharedWindow.isPreparing {
            clearReading()
            showCaptureStatus("Choose a browser window", "Confirm the window in the macOS picker")
            return 240_000_000
        }

        let sharedFrame = sharedWindow.frame
        if sharedWindow.hasSource {
            guard sharedFrame != nil else {
                clearReading()
                showCaptureStatus("Waiting for the browser window", "Keep the window with the board open")
                return 330_000_000
            }
        } else if !CGPreflightScreenCaptureAccess() {
            showPermissionNeeded()
            if captureHadAccess {
                captureHadAccess = false
                await capture.reset()
            }
            return 1_000_000_000
        }
        captureHadAccess = true
        if model.permissionNeeded { model.permissionNeeded = false }
        if !model.manualSelectionAvailable { model.manualSelectionAvailable = true }
        if let manualRegion, NSScreen.forDisplay(manualRegion.displayID) == nil {
            setManualRegion(nil)
        }

        let desktop = DesktopVisibility.current()
        if let sharedFrame, sharedFrame.imageID == checkedImageID, sharedFrame.continuityID == continuityID,
           !confirmation.awaitingSecondSample,
           let sourceWindow, let region {
            let board = CaptureGeometry.project(region.normalized, into: CGDisplayBounds(region.displayID))
            if desktop.visibleWindow(containing: board, matching: sourceWindow.id) == sourceWindow {
                return 240_000_000
            }
        }
        let generation = captureGeneration
        do {
            let regionAtStart = manualRegion
            let reading: ScreenReading?
            if let sharedFrame {
                reading = await capture.read(shared: sharedFrame, manual: regionAtStart, desktop: desktop)
            } else {
                reading = try await capture.read(preferred: region?.displayID, manual: regionAtStart,
                                                 desktop: desktop)
            }
            guard !Task.isCancelled else { return 0 }
            guard selection == nil, regionAtStart == manualRegion,
                  generation == captureGeneration, !sharedWindow.isPreparing,
                  (sharedFrame != nil) == sharedWindow.hasSource else { return 160_000_000 }
            if let sharedFrame {
                guard let latest = sharedWindow.frame, latest.streamID == sharedFrame.streamID,
                      latest.continuityID == sharedFrame.continuityID, latest.geometry == sharedFrame.geometry else {
                    clearReading()
                    Diagnostics.capture.debug("Discarded result across a capture change")
                    return 160_000_000
                }
                if latest.imageID != sharedFrame.imageID, let reading {
                    let board = CaptureGeometry.project(reading.region.normalized,
                                                        into: CGDisplayBounds(reading.region.displayID))
                    guard DesktopVisibility.current().visibleWindow(containing: board, matching: reading.window.id)
                            == reading.window else {
                        clearReading()
                        return 160_000_000
                    }
                }
                sharedWindow.trackBoard(reading?.windowBoardArea, in: sharedFrame)
            }
            checkedImageID = sharedFrame?.imageID
            accept(reading, streamID: sharedFrame?.streamID, continuityID: sharedFrame?.continuityID)
        } catch {
            if !Task.isCancelled, selection == nil, generation == captureGeneration {
                clearReading()
                status("Display unavailable", "Checking the display connection…", available: false)
            }
        }
        if confirmation.awaitingSecondSample { return 45_000_000 }
        return region == nil ? 330_000_000 : 100_000_000
    }

    private func showCaptureStatus(_ title: String, _ detail: String) {
        if model.permissionNeeded { model.permissionNeeded = false }
        if model.manualSelectionAvailable { model.manualSelectionAvailable = false }
        status(title, detail, available: false)
    }

    private func showPermissionNeeded() {
        clearReading()
        if model.manualSelectionAvailable { model.manualSelectionAvailable = false }
        if !model.permissionNeeded { model.permissionNeeded = true }
        if #available(macOS 15.2, *) {
            status("Window access required", sharedWindow.message ?? "Share the window with the chessboard",
                   available: false)
        } else {
            status("Screen access required", "Allow screen capture in macOS settings",
                   available: false)
        }
    }

    private func accept(_ reading: ScreenReading?, streamID: UUID?, continuityID: UUID?) {
        guard let reading, reading.sample.isFresh, isForeground(reading.window),
              let screen = NSScreen.forDisplay(reading.region.displayID) else {
            clearReading()
            status("Find the board", "", available: false)
            return
        }
        if sourceWindow?.identity != reading.window.identity || self.streamID != streamID ||
            self.continuityID != continuityID {
            clearReading()
        }
        boardSession.useWindow(reading.window.identity, streamID: streamID)

        if region?.displayID != reading.region.displayID {
            if panel.panel.screen?.displayID != reading.region.displayID ||
                panel.panel.frame.intersects(screen.rect(for: reading.region)) {
                panel.placeBesideBoard(screen.rect(for: reading.region), on: screen)
            }
        }
        sourceWindow = reading.window
        self.streamID = streamID
        self.continuityID = continuityID
        region = reading.region
        lastObserved = reading.board
        lastSample = reading.sample
        guard let observed = reading.board else {
            if model.fenImportAvailable { model.fenImportAvailable = false }
            confirmation = BoardConfirmation()
            candidateObservedAt = nil
            current = nil
            invalidateAnalysis()
            status("Recognizing pieces…", "Keep the entire board visible", available: false)
            return
        }
        let turn = observed.turnHint
        guard let repeatCount = confirmation.record(observed, sample: reading.sample) else { return }
        if repeatCount == 1 { candidateObservedAt = reading.sample.capturedAt }

        let orientation = boardSession.orientation(observed)
        let pieces = observed.position(bottom: orientation)
        let newGame = boardSession.newGameOrientation(observed, preferred: orientation, pieces: pieces) != nil
        if current != nil || repeatCount >= 2,
           let position = boardSession.tracker.position, position.board == pieces, !newGame,
           !boardSession.tracker.shouldRecheckTurn(turn) || repeatCount > 2 {
            boardSession.orient(orientation)
            show(position)
            return
        }
        if current != nil {
            current = nil
            invalidateAnalysis()
        }
        if repeatCount == 1 {
            if model.fenImportAvailable { model.fenImportAvailable = false }
            status("Checking the position…", "Updating the board after the move", available: false)
            return
        }
        if repeatCount > 2 { return }

        if newGame { model.evaluation = nil }
        if let position = boardSession.resolve(observed) {
            show(position)
        } else {
            if !model.fenImportAvailable { model.fenImportAvailable = true }
            status("Determining whose turn it is", "A hint appears once a move is recognized", available: false)
        }
    }

    private func show(_ position: Position) {
        if model.fenImportAvailable { model.fenImportAvailable = false }
        let changed = current != position
        current = position
        if changed {
            invalidateAnalysis()
            refresh()
        } else {
            showCurrentOverlay()
        }
    }

    private func showCurrentOverlay() {
        guard model.analysisEnabled, activeSearch?.level == model.playLevel,
              let bestMove, let bottom = boardSession.bottom, let region else { return }
        overlay.show(bestMove, bottom: bottom, region: region, style: model.hintStyle)
    }

    private func refresh() {
        let tracker = boardSession.tracker
        guard let current, let base = tracker.base, let sourceWindow else { return }
        if !model.analysisEnabled {
            if let engineError {
                status("Stockfish unavailable", engineError, available: true)
            } else {
                status("Board found", "You can turn on auto analysis", available: true)
            }
            return
        }
        guard current.hasLegalMoves else {
            status("Game over", "Open a new position", available: true)
            return
        }
        status("Analyzing…", "Stockfish is looking for a move", available: true)
        let id = UUID()
        let level = model.playLevel
        let observedAt = candidateObservedAt.flatMap { $0.duration(to: .now) < .seconds(2) ? $0 : nil } ?? .now
        activeSearch = ActiveSearch(id: id, position: current, level: level, window: sourceWindow.identity,
                                    streamID: streamID, continuityID: continuityID,
                                    observedAt: observedAt)
        candidateObservedAt = nil
        hintInterval = Diagnostics.performance.beginInterval("First hint")
        engine.analyze(SearchRequest(id: id, base: base, moves: tracker.moves, level: level),
                       showEvaluation: model.showEvaluation)
    }

    private func analysisToggled(_ enabled: Bool) {
        guard enabled == model.analysisEnabled else { return }
        if enabled { engineError = nil } else { model.evaluation = nil }
        invalidateAnalysis()
        refresh()
    }

    private func levelChanged(_ level: PlayLevel) {
        guard model.analysisEnabled, model.playLevel == level, activeSearch?.level != level else { return }
        invalidateAnalysis()
        refresh()
    }

    private func received(_ id: UUID, _ result: EngineOutput) {
        guard let current = searchPosition(id), let move = result.line.first,
              result.depth >= bestDepth, (result.depth >= 8 || bestMove != nil),
              current.playing(move) != nil else { return }
        bestDepth = result.depth
        present(move, continuation: continuation(result.line, from: current))
    }

    private func finished(_ id: UUID, _ move: Move?, _ result: EngineOutput?) {
        guard let current = searchPosition(id),
              let move, current.playing(move) != nil, bestMove != move else { return }
        present(move, continuation: continuation(result?.line ?? [move], from: current))
    }

    private func continuation(_ line: [Move], from position: Position) -> String {
        let moves = line.prefix(5)
        if let formattedContinuation, formattedContinuation.moves.elementsEqual(moves) {
            return formattedContinuation.text
        }
        let text = position.continuation(line, includeMoveNumbers: !boardSession.tracker.recoveredFromBoard)
        formattedContinuation = (Array(moves), text)
        return text
    }

    private func searchPosition(_ id: UUID) -> Position? {
        let latest = sharedWindow.frame
        guard let search = activeSearch, search.id == id, search.position == current,
              search.level == model.playLevel,
              search.window == sourceWindow?.identity,
              search.streamID == streamID, search.streamID == latest?.streamID,
              search.continuityID == continuityID, search.continuityID == latest?.continuityID,
              search.streamID != nil || !sharedWindow.hasSource else { return nil }
        return search.position
    }

    private func present(_ move: Move, continuation: String) {
        guard model.analysisEnabled, let current, boardSession.bottom != nil, let region, let sourceWindow,
              isForeground(sourceWindow) else { return }
        if bestMove == nil {
            let board = CaptureGeometry.project(region.normalized, into: CGDisplayBounds(region.displayID))
            guard DesktopVisibility.current().visibleWindow(containing: board, matching: sourceWindow.id)
                    == sourceWindow else {
                desktopChanged()
                return
            }
            endHintInterval(shown: true)
        }
        status(current.turn == .white ? "White to move" : "Black to move", "", available: true)
        let hint = DisplayedHint(move: move.display, continuation: continuation)
        if model.hint != hint { model.hint = hint }
        bestMove = move
        showCurrentOverlay()
    }

    private func invalidateAnalysis() {
        endHintInterval(shown: false)
        activeSearch = nil
        bestMove = nil
        if !model.evaluationPending { model.evaluationPending = true }
        bestDepth = 0
        formattedContinuation = nil
        if model.hint != nil { model.hint = nil }
        overlay.hide()
        engine.analyze(nil)
    }

    private func endHintInterval(shown: Bool) {
        if let hintInterval {
            Diagnostics.performance.endInterval("First hint", hintInterval, "shown=\(shown)")
            self.hintInterval = nil
        }
        if shown, let activeSearch {
            let elapsed = activeSearch.observedAt.duration(to: .now).components
            let milliseconds = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
            Diagnostics.performance.emitEvent("First hint shown", "\(milliseconds) ms from first observation")
        }
    }

    private func engineFailed(_ message: String) {
        engineError = message
        if model.analysisEnabled { model.analysisEnabled = false }
        invalidateAnalysis()
        status("Stockfish unavailable", message, available: current != nil)
    }

    private func clearReading() {
        if model.evaluation != nil { model.evaluation = nil }
        region = nil
        sourceWindow = nil
        lastObserved = nil
        lastSample = nil
        candidateObservedAt = nil
        if model.fenImportAvailable { model.fenImportAvailable = false }
        confirmation = BoardConfirmation()
        streamID = nil
        continuityID = nil
        current = nil
        invalidateAnalysis()
    }

    private func isForeground(_ window: DesktopWindow) -> Bool {
        let foreground = DesktopVisibility.foregroundProcess
        return foreground == window.owner || foreground == ProcessInfo.processInfo.processIdentifier
    }

    private func selectBoard() {
        guard selection == nil else { return }
        let screen = region.flatMap { NSScreen.forDisplay($0.displayID) } ??
            NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panel.panel.screen
        guard let screen,
              let picker = BoardSelection(screen: screen, initial: region, finish: { [weak self] region in
                  guard let self else { return }
                  self.selection = nil
                  if let region { self.setManualRegion(region) }
                  self.scanUpdates?.yield(())
                  self.panel.panel.orderFrontRegardless()
              }) else { return }
        model.disclosure = nil
        invalidateAnalysis()
        current = nil
        selection = picker
        picker.show()
    }

    private func setManualRegion(_ region: ScreenRegion?) {
        manualRegion = region
        captureGeneration &+= 1
        model.usingManualSelection = region != nil
        model.disclosure = nil
        clearReading()
        scanUpdates?.yield(())
    }

    private func pastePosition() {
        let latest = sharedWindow.frame
        let evidence = latest?.imageID == checkedImageID ? latest?.sample ?? lastSample : lastSample
        guard let observed = lastObserved, evidence?.isFresh == true,
              streamID == latest?.streamID, continuityID == latest?.continuityID,
              !sharedWindow.hasSource || latest != nil,
              let text = NSPasteboard.general.string(forType: .string),
              let position = Position(fen: text) else {
            status("Could not import position", "Copy the full FEN string and try again", available: false)
            return
        }
        let orientation = boardSession.orientation(observed)
        guard let matched = [orientation, orientation.opposite].first(where: {
            observed.position(bottom: $0) == position.board
        }) else {
            status("FEN does not match the board", "Copy the FEN for the visible position", available: false)
            return
        }
        if current != position { model.evaluation = nil }
        boardSession.importPosition(position, bottom: matched)
        model.disclosure = nil
        show(position)
    }

    private func status(_ title: String, _ detail: String, available: Bool) {
        if model.statusTitle != title { model.statusTitle = title }
        if model.statusDetail != detail { model.statusDetail = detail }
        if model.canAnalyze != available { model.canAnalyze = available }
    }
}
