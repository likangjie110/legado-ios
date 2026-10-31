import OSLog

enum CoreLogger {
    private static let subsystem = "io.legado.core"

    static let script = Logger(subsystem: subsystem, category: "script")
    static let source = Logger(subsystem: subsystem, category: "source")
    static let replacement = Logger(subsystem: subsystem, category: "replacement")
}
