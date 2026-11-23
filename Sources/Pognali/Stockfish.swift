import ChessCore
import Darwin
import Foundation

struct SearchRequest: Equatable {
    let id: UUID
    let base: Position
    let moves: [Move]

    var positionCommand: String {
        let command = "position fen \(base.fen)"
        return moves.isEmpty ? command : command + " moves " + moves.map(\.uci).joined(separator: " ")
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
    private var received = Data()
    private var desired: SearchRequest?
    private let executable: URL
    private let timeouts: Timeouts
    private var watchdog: Task<Void, Never>?
    private var recoveryAttempted = false
    var onLine: (UUID, EngineOutput) -> Void = { _, _ in }
    var onBestMove: (UUID, Move?) -> Void = { _, _ in }
    var onError: (String) -> Void = { _ in }

    init(executable: URL = Stockfish.bundledExecutable, timeouts: Timeouts = Timeouts()) {
        self.executable = executable
        self.timeouts = timeouts
    }

    nonisolated static var bundledExecutable: URL {
        if let path = ProcessInfo.processInfo.environment["POGNALI_STOCKFISH"] {
            return URL(fileURLWithPath: path)
        }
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

    private func discardProcess(force: Bool = false) {
        transition(to: .stopped)
        let current = process
        process = nil
        output?.fileHandleForReading.readabilityHandler = nil
        if let current, current.isRunning {
            if force {
                kill(current.processIdentifier, SIGKILL)
            } else {
                current.terminate()
            }
        }
        input = nil
        output = nil
        writer = nil
        received.removeAll()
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

        output.fileHandleForReading.readabilityHandler = { [weak self, weak process] reader in
            let bytes = reader.availableData
            if bytes.isEmpty {
                reader.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async {
                guard let self, let process, self.process === process else { return }
                self.consume(bytes)
            }
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                guard self?.process === ended else { return }
                self?.recover("Stockfish stopped. Turn auto analysis on again.")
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

    private func consume(_ data: Data) {
        received.append(data)
        while let end = received.firstIndex(of: 10) {
            let line = String(decoding: received.prefix(upTo: end), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            received.removeSubrange(...end)
            handle(line)
        }
    }

    private func handle(_ line: String) {
        if line.hasPrefix("info string CRITICAL ERROR") {
            fail("Stockfish rejected the position. Return to the starting position.")
            return
        }
        switch phase {
        case .handshake where line == "uciok":
            transition(to: .preparing, timeout: timeouts.startup)
            let threads = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 2))
            send("setoption name Threads value \(threads)")
            send("setoption name Hash value 64")
            send("setoption name UCI_LimitStrength value false")
            send("setoption name Skill Level value 20")
            send("setoption name MultiPV value 1")
            send("isready")
        case .preparing where line == "readyok":
            transition(to: .ready)
            startPendingSearch()
        case .searching(let id):
            if line.hasPrefix("bestmove ") {
                let move = line.split(separator: " ").dropFirst().first.flatMap { Move(uci: $0) }
                transition(to: .ready)
                recoveryAttempted = false
                onBestMove(id, move)
            } else if let result = EngineOutput(info: line) {
                onLine(id, result)
            }
        case .stopping where line.hasPrefix("bestmove "):
            transition(to: .ready)
            recoveryAttempted = false
            startPendingSearch()
        default:
            break
        }
    }

    private func startPendingSearch() {
        guard case .ready = phase, let desired else { return }
        transition(to: .searching(desired.id), timeout: timeouts.search)
        send(desired.positionCommand)
        send("go movetime 2500")
    }

    private func send(_ command: String) {
        guard let handle = input?.fileHandleForWriting, let writer, let process else { return }
        writer.async { [weak self, weak process] in
            do {
                try handle.write(contentsOf: Data((command + "\n").utf8))
            } catch {
                DispatchQueue.main.async { [weak self, weak process] in
                    guard let self, let process, self.process === process else { return }
                    self.recover("Lost the connection to Stockfish.")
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
            self?.recover("Stockfish did not respond. Turn auto analysis on again.")
        }
    }

    private func recover(_ message: String) {
        if case .ready = phase { desired = nil }
        discardProcess(force: true)
        guard desired != nil else { return }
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
