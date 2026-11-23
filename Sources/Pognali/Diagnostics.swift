import OSLog

enum Diagnostics {
    static let subsystem = "io.github.kirillalexandrowitsch.pognali"
    static let performance = OSSignposter(subsystem: subsystem, category: "performance")
    static let capture = Logger(subsystem: subsystem, category: "capture")
    static let engine = Logger(subsystem: subsystem, category: "engine")
}
