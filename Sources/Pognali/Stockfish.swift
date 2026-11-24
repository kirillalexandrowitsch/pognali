import ChessCore
import Darwin
import Foundation

struct SearchRequest: Equatable, Sendable {
    let id: UUID
    let base: Position
    let moves: [Move]
    let level: PlayLevel
    let restrictedMove: Move?

    init(id: UUID, base: Position, moves: [Move], level: PlayLevel = .highest, restrictedMove: Move? = nil) {
        self.id = id
        self.base = base
        self.moves = moves
        self.level = level
        self.restrictedMove = restrictedMove
    }

    var positionCommand: String {
        let command = "position fen \(base.fen)"
        return moves.isEmpty ? command : command + " moves " + moves.map(\.uci).joined(separator: " ")
    }

    var searchCommand: String {
        let time = level.mistakeChance == nil ? 2500 : 500
        let command = "go movetime \(time)"
        return restrictedMove.map { command + " searchmoves " + $0.uci } ?? command
    }
}

private enum EngineEvent: Sendable {
    case handshake, ready, rejectedPosition
    case info(EngineOutput)
    case bestMove(Move?)

    init?(_ line: String) {
        switch line {
        case "uciok": self = .handshake
        case "readyok": self = .ready
        case let line where line.hasPrefix("info string CRITICAL ERROR"): self = .rejectedPosition
        case let line where line.hasPrefix("bestmove "):
            guard let token = line.split(separator: " ").dropFirst().first else { return nil }
            if token == "(none)" || token == "0000" {
                self = .bestMove(nil)
            } else if let move = Move(uci: token) {
                self = .bestMove(move)
            } else {
                return nil
            }
        default:
            guard line.hasPrefix("info "), let info = EngineOutput(info: line) else { return nil }
            self = .info(info)
        }
    }
}

private final class EngineOutputReader: @unchecked Sendable {
    enum Failure: Error { case oversizedLine, backlog }
    typealias Continuation = AsyncThrowingStream<EngineEvent, Error>.Continuation

    private let lock = NSLock()
    private var line = Data()
    private let maximumLineLength = 16_384

    func read(_ handle: FileHandle, into continuation: Continuation) {
        let done = lock.withLock {
            let bytes = handle.availableData
            guard !bytes.isEmpty else {
                continuation.finish()
                return true
            }
            var start = bytes.startIndex
            while start < bytes.endIndex {
                let newline = bytes[start...].firstIndex(of: 10)
                let end = newline ?? bytes.endIndex
                guard line.count + end - start <= maximumLineLength else {
                    continuation.finish(throwing: Failure.oversizedLine)
                    return true
                }
                line.append(contentsOf: bytes[start..<end])
                guard let newline else { return false }
                if let event = EngineEvent(String(decoding: line, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)) {
                    switch continuation.yield(event) {
                    case .enqueued: break
                    case .dropped:
                        continuation.finish(throwing: Failure.backlog)
                        return true
                    case .terminated: return true
                    @unknown default: return true
                    }
                }
                line.removeAll(keepingCapacity: true)
                start = newline + 1
            }
            return false
        }
        if done { handle.readabilityHandler = nil }
    }
}

@MainActor
final class Stockfish {
    struct Timeouts {
        var startup: Duration = .seconds(5)
        var stop: Duration = .seconds(1)
        var search: Duration = .seconds(5)
    }

    private enum Phase {
        case stopped, handshake, preparing, ready, searching(UUID), stopping
    }

    private var phase = Phase.stopped
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var writer: DispatchQueue?
    private var reading: Task<Void, Never>?
    private var desired: SearchRequest?
    private var appliedElo: Int?
    private var latestLine: EngineOutput?
    private let executable: URL
    private let timeouts: Timeouts
    private var watchdog: Task<Void, Never>?
    private var recoveryAttempted = false
    var onLine: (UUID, EngineOutput) -> Void = { _, _ in }
    var onBestMove: (UUID, Move?, EngineOutput?) -> Void = { _, _, _ in }
    var onError: (String) -> Void = { _ in }

    init(executable: URL = Stockfish.bundledExecutable, timeouts: Timeouts = Timeouts()) {
        self.executable = executable
        self.timeouts = timeouts
    }

    nonisolated static var bundledExecutable: URL {
        #if DEBUG
        if let path = ProcessInfo.processInfo.environment["POGNALI_STOCKFISH"] {
            return URL(fileURLWithPath: path)
        }
        #endif
        return Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/stockfish")
    }

    func analyze(_ request: SearchRequest?) {
        guard desired != request else { return }
        desired = request
        switch phase {
        case .stopped:
            if request != nil {
                recoveryAttempted = false
                launch()
            }
        case .ready:
            startPendingSearch()
        case .searching:
            transition(to: .stopping, timeout: timeouts.stop)
            send("stop")
        case .handshake, .preparing, .stopping:
            break
        }
    }

    func close() {
        desired = nil
        recoveryAttempted = false
        discardProcess()
    }

    private func discardProcess() {
        transition(to: .stopped)
        let current = process
        process = nil
        reading?.cancel()
        reading = nil
        output?.fileHandleForReading.readabilityHandler = nil
        if let current, current.isRunning { kill(current.processIdentifier, SIGKILL) }
        input = nil
        output = nil
        writer = nil
        appliedElo = nil
        latestLine = nil
    }

    private func launch() {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            fail("Stockfish is missing. Launch the packaged Pognali app.")
            return
        }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let inputHandle = input.fileHandleForWriting
        guard fcntl(inputHandle.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            fail("Could not connect to Stockfish.")
            return
        }
        process.executableURL = executable
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        self.process = process
        self.input = input
        self.output = output
        writer = DispatchQueue(label: "io.github.kirillalexandrowitsch.pognali.stockfish")

        let reader = EngineOutputReader()
        let (events, continuation) = AsyncThrowingStream<EngineEvent, Error>
            .makeStream(bufferingPolicy: .bufferingOldest(128))
        output.fileHandleForReading.readabilityHandler = { handle in
            reader.read(handle, into: continuation)
        }
        reading = Task { [weak self, weak process] in
            do {
                for try await event in events {
                    guard let self, let process, self.process === process, !Task.isCancelled else { return }
                    self.handle(event)
                }
                guard let self, let process, self.process === process, !Task.isCancelled else { return }
                self.recover("Stockfish stopped. Turn auto analysis on again.", reason: "closed output")
            } catch {
                guard let self, let process, self.process === process, !Task.isCancelled else { return }
                self.recover("Lost the connection to Stockfish.", reason: "invalid or excessive output")
            }
        }

        do {
            try process.run()
            transition(to: .handshake, timeout: timeouts.startup)
            send("uci")
        } catch {
            fail("Could not start Stockfish.")
        }
    }

    private func handle(_ event: EngineEvent) {
        switch (phase, event) {
        case (_, .rejectedPosition):
            fail("Stockfish rejected the position. Return to the starting position.")
        case (.handshake, .handshake):
            transition(to: .preparing, timeout: timeouts.startup)
            let threads = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 2))
            send("setoption name Threads value \(threads)")
            send("setoption name Hash value 64")
            send("setoption name UCI_LimitStrength value false")
            send("setoption name Skill Level value 20")
            send("setoption name MultiPV value 1")
            send("isready")
        case (.preparing, .ready):
            transition(to: .ready)
            startPendingSearch()
        case (.searching(let id), .bestMove(let move)):
            let line = latestLine.flatMap { $0.line.first == move ? $0 : nil }
            transition(to: .ready)
            recoveryAttempted = false
            onBestMove(id, move, line)
        case (.searching(let id), .info(let result)):
            latestLine = result
            if desired?.level == .highest { onLine(id, result) }
        case (.stopping, .bestMove):
            transition(to: .ready)
            recoveryAttempted = false
            startPendingSearch()
        default:
            break
        }
    }

    private func startPendingSearch() {
        guard case .ready = phase, let desired else { return }
        let elo = desired.level.uciElo
        var commands: [String] = []
        if appliedElo != elo {
            if let elo { commands.append("setoption name UCI_Elo value \(elo)") }
            commands.append("setoption name UCI_LimitStrength value \(elo != nil)")
            appliedElo = elo
        }
        let options = commands
        latestLine = nil
        transition(to: .searching(desired.id), timeout: timeouts.search)
        send { (options + [desired.positionCommand, desired.searchCommand]).joined(separator: "\n") }
    }

    private func send(_ command: String) {
        send { command }
    }

    private func send(_ command: @escaping @Sendable () -> String) {
        guard let handle = input?.fileHandleForWriting, let writer, let process else { return }
        writer.async { [weak self, weak process] in
            do {
                try handle.write(contentsOf: Data((command() + "\n").utf8))
            } catch {
                DispatchQueue.main.async { [weak self, weak process] in
                    guard let self, let process, self.process === process else { return }
                    self.recover("Lost the connection to Stockfish.", reason: "write failure")
                }
            }
        }
    }

    private func transition(to phase: Phase, timeout: Duration? = nil) {
        watchdog?.cancel()
        watchdog = nil
        self.phase = phase
        guard let timeout else { return }
        watchdog = Task { [weak self] in
            do {
                try await Task.sleep(for: timeout)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.recover("Stockfish did not respond. Turn auto analysis on again.", reason: "timeout")
        }
    }

    private func recover(_ message: String, reason: StaticString) {
        if case .ready = phase { desired = nil }
        discardProcess()
        guard desired != nil else { return }
        Diagnostics.engine.debug("Engine recovery: \(String(describing: reason), privacy: .public)")
        guard !recoveryAttempted else {
            fail(message)
            return
        }
        recoveryAttempted = true
        launch()
    }

    private func fail(_ message: String) {
        close()
        onError(message)
    }
}
