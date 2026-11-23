import AppKit
import ChessCore
import Combine

@MainActor
final class AnalysisCoordinator {
    private let model: PanelModel
    private let panel: PanelController
    private let capture = ScreenCapture()
    private let overlay = BoardOverlay()
    private let engine = Stockfish()
    private var tracker = PositionTracker()
    private var startPosition = Position.initial
    private var bottom: Side?
    private var player: Side?
    private var region: ScreenRegion?
    private var current: Position?
    private var candidate: [Piece?]?
    private var repeatCount = 0
    private var requestedPermission = false
    private var searchID: UUID?
    private var bestMove: Move?
    private var bestDepth = 0
    private var loop: Task<Void, Never>?
    private var subscription: AnyCancellable?

    init(model: PanelModel, panel: PanelController) {
        self.model = model
        self.panel = panel
        model.requestPermission = { [weak self] in self?.requestPermission() }
        subscription = model.$analysisEnabled.dropFirst().sink { [weak self] enabled in
            DispatchQueue.main.async { self?.analysisToggled(enabled) }
        }
        engine.onLine = { [weak self] id, result in self?.received(id, result) }
        engine.onBestMove = { [weak self] id, move in self?.finished(id, move) }
        engine.onError = { [weak self] message in self?.engineFailed(message) }
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = await self.scan()
                try? await Task.sleep(nanoseconds: interval)
            }
        }
    }

    func close() {
        loop?.cancel()
        loop = nil
        overlay.hide()
        engine.close()
    }

    private func requestPermission() {
        if !requestedPermission {
            requestedPermission = true
            if CGRequestScreenCaptureAccess() { return }
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func scan() async -> UInt64 {
        guard CGPreflightScreenCaptureAccess() else {
            if !model.permissionNeeded { model.permissionNeeded = true }
            clearReading()
            status("Нужен доступ к экрану", "Разреши захват экрана в настройках macOS", available: false)
            return 1_000_000_000
        }
        if model.permissionNeeded { model.permissionNeeded = false }

        do {
            let reading = try await capture.read(preferred: region?.displayID, manual: nil)
            guard !Task.isCancelled else { return 0 }
            accept(reading)
        } catch {
            if !Task.isCancelled {
                clearReading()
                status("Экран недоступен", "Проверяем подключение дисплея…", available: false)
            }
        }
        return region == nil ? 650_000_000 : 240_000_000
    }

    private func accept(_ reading: ScreenReading?) {
        guard let reading, let screen = NSScreen.forDisplay(reading.region.displayID) else {
            clearReading()
            status("Ищем доску…", "Открой доску для тренировки", available: false)
            return
        }

        if region?.displayID != reading.region.displayID {
            model.displayName = displayName(reading.region.displayID)
            if panel.panel.screen?.displayID != reading.region.displayID ||
                panel.panel.frame.intersects(screen.rect(for: reading.region)) {
                panel.placeBesideBoard(screen.rect(for: reading.region), on: screen)
            }
        }
        region = reading.region
        guard let observed = reading.board else {
            candidate = nil
            current = nil
            invalidateAnalysis()
            status("Распознаём фигуры…", "Оставь доску полностью видимой", available: false)
            return
        }

        let orientation = bottom ?? observed.likelyBottom
        let board = observed.position(bottom: orientation)
        if candidate == board {
            repeatCount += 1
        } else {
            candidate = board
            repeatCount = 1
        }

        if let position = tracker.position, position.board == board {
            show(position)
            return
        }
        if current != nil {
            current = nil
            invalidateAnalysis()
        }
        if repeatCount == 1 {
            status("Проверяем позицию…", "Обновляем доску после хода", available: false)
            return
        }
        if repeatCount > 2 { return }

        if let position = tracker.observe(board) {
            rememberOrientation(orientation)
            show(position)
        } else if let position = tracker.observe(observed.position(bottom: orientation.opposite)) {
            rememberOrientation(orientation.opposite)
            candidate = position.board
            show(position)
        } else {
            status("Доска найдена", "Начни со стартовой позиции, чтобы отследить ходы", available: false)
        }
    }

    private func rememberOrientation(_ side: Side) {
        bottom = side
        if player == nil { player = side }
    }

    private func show(_ position: Position) {
        let changed = current != position
        current = position
        if changed {
            invalidateAnalysis()
            refresh()
        } else if let bestMove, let bottom, let region {
            overlay.show(bestMove, bottom: bottom, region: region)
        }
    }

    private func refresh() {
        guard let current else { return }
        if !model.analysisEnabled {
            status("Доска найдена", "Можно включить автоанализ", available: true)
            return
        }
        guard !current.legalMoves().isEmpty else {
            status("Партия завершена", "Открой новую позицию", available: true)
            return
        }
        if current.turn != player {
            status("Ход бота", "Позиция обновится после ответа", available: true)
        } else {
            status("Анализируем…", "Stockfish подбирает ход", available: true)
        }
        let id = UUID()
        searchID = id
        engine.analyze(SearchRequest(id: id, base: startPosition, moves: tracker.moves))
    }

    private func analysisToggled(_ enabled: Bool) {
        guard enabled == model.analysisEnabled else { return }
        invalidateAnalysis()
        refresh()
    }

    private func received(_ id: UUID, _ result: EngineOutput) {
        guard id == searchID, let current, current.turn == player, let move = result.line.first,
              result.depth >= bestDepth, (result.depth >= 8 || bestMove != nil),
              current.playing(move) != nil else { return }
        bestDepth = result.depth
        present(move, evaluation: result.score?.display(for: current.turn),
                continuation: current.continuation(result.line))
    }

    private func finished(_ id: UUID, _ move: Move?) {
        guard id == searchID, let current, current.turn == player,
              let move, current.playing(move) != nil, bestMove != move else { return }
        present(move, evaluation: nil, continuation: current.continuation([move]))
    }

    private func present(_ move: Move, evaluation: String?, continuation: String) {
        guard let current, let bottom, let region else { return }
        status(current.turn == .white ? "Ход белых" : "Ход чёрных", "", available: true)
        let hint = DisplayedHint(move: move.display, evaluation: evaluation, continuation: continuation)
        if model.hint != hint { model.hint = hint }
        bestMove = move
        overlay.show(move, bottom: bottom, region: region)
    }

    private func invalidateAnalysis() {
        searchID = nil
        bestMove = nil
        bestDepth = 0
        if model.hint != nil { model.hint = nil }
        overlay.hide()
        engine.analyze(nil)
    }

    private func engineFailed(_ message: String) {
        if model.analysisEnabled { model.analysisEnabled = false }
        invalidateAnalysis()
        status("Stockfish недоступен", message, available: current != nil)
    }

    private func clearReading() {
        region = nil
        candidate = nil
        repeatCount = 0
        current = nil
        invalidateAnalysis()
    }

    private func status(_ title: String, _ detail: String, available: Bool) {
        if model.statusTitle != title { model.statusTitle = title }
        if model.statusDetail != detail { model.statusDetail = detail }
        if model.canAnalyze != available { model.canAnalyze = available }
    }

    private func displayName(_ id: CGDirectDisplayID) -> String {
        if let index = NSScreen.screens.firstIndex(where: { $0.displayID == id }) {
            return "Дисплей \(index + 1)"
        }
        return "Погнали"
    }
}
