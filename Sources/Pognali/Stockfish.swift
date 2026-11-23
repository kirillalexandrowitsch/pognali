import ChessCore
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
    private enum Phase {
        case stopped, handshake, preparing, ready, searching(UUID), stopping
    }

    private var phase = Phase.stopped
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var received = Data()
    private var desired: SearchRequest?
    private var executable: URL
    var onLine: (UUID, EngineOutput) -> Void = { _, _ in }
    var onBestMove: (UUID, Move?) -> Void = { _, _ in }
    var onError: (String) -> Void = { _ in }

    init(executable: URL = Stockfish.bundledExecutable) {
        self.executable = executable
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
            if request != nil { launch() }
        case .ready:
            startPendingSearch()
        case .searching:
            phase = .stopping
            send("stop")
        case .handshake, .preparing, .stopping:
            break
        }
    }

    func close() {
        let current = process
        process = nil
        output?.fileHandleForReading.readabilityHandler = nil
        if let current, current.isRunning {
            if let input { try? input.fileHandleForWriting.write(contentsOf: Data("quit\n".utf8)) }
            current.terminate()
        }
        input = nil
        output = nil
        desired = nil
        received.removeAll()
        phase = .stopped
    }

    private func launch() {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            fail("Stockfish is missing. Launch the packaged Pognali app.")
            return
        }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        self.process = process
        self.input = input
        self.output = output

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
                self?.fail("Stockfish stopped. Turn auto analysis on again.")
            }
        }

        do {
            try process.run()
            phase = .handshake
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
            phase = .preparing
            let threads = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 2))
            send("setoption name Threads value \(threads)")
            send("setoption name Hash value 64")
            send("setoption name UCI_LimitStrength value false")
            send("setoption name Skill Level value 20")
            send("setoption name MultiPV value 1")
            send("isready")
        case .preparing where line == "readyok":
            phase = .ready
            startPendingSearch()
        case .searching(let id):
            if line.hasPrefix("bestmove ") {
                let move = line.split(separator: " ").dropFirst().first.flatMap { Move(uci: $0) }
                phase = .ready
                onBestMove(id, move)
            } else if let result = EngineOutput(info: line) {
                onLine(id, result)
            }
        case .stopping where line.hasPrefix("bestmove "):
            phase = .ready
            startPendingSearch()
        default:
            break
        }
    }

    private func startPendingSearch() {
        guard case .ready = phase, let desired else { return }
        phase = .searching(desired.id)
        send(desired.positionCommand)
        send("go movetime 2500")
    }

    private func send(_ command: String) {
        guard let input else { return }
        do {
            try input.fileHandleForWriting.write(contentsOf: Data((command + "\n").utf8))
        } catch {
            fail("Lost the connection to Stockfish.")
        }
    }

    private func fail(_ message: String) {
        close()
        onError(message)
    }
}
