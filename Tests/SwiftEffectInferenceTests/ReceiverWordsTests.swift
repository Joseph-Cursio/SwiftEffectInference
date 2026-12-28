import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// A logger, a metric or a coder is known by a whole word in its name. Part of a word isn't enough:
/// `dialog.error("x")` was observational because "dialog" has "log" in it
/// (https://github.com/Joseph-Cursio/SwiftEffectInference/issues/46).
@Suite("A receiver is known by the words of its name")
struct ReceiverWordsTests {

    private func effect(of call: String) throws -> Effect? {
        let expression = try #require(Parser.parse(source: call).statements.first?.item.as(ExprSyntax.self))
        return CallSiteEffectInferrer.infer(
            call: try #require(expression.as(FunctionCallExprSyntax.self)), imports: ["Metrics", "Foundation"]
        )
    }

    @Test("a logger", arguments: [
        "log", "Log", "LOG", "logger", "Logger", "logging",
        "requestLogger", "auditLog", "logHandler", "keyLogManager",
        "os_log", "_logger", "LOGGER_MAIN", "logger1", "log2",
        // An abbreviation in capitals is a word of its own.
        "OSLog", "DDLogger", "HTTPLogHandler", "appLOG", "logB",
        // The system's own loggers, written as one word.
        "oslog", "syslog",
        "`log`", "self.logger", "context.logger?", "logger!",
    ])
    func loggers(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).info(\"x\")") == .observational)
    }

    /// `extension Logger { static let login = Logger(…) }` is how categories are often declared.
    @Test("a logger that its type has a name for", arguments: [
        "Logger.login", "Logger.network", "AppLog.catalog", "Log.shared", "os.Logger.auth", "OSLog.dialog?",
        "_Logger.main",
    ])
    func categories(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).info(\"x\")") == .observational)
    }

    @Test("a category's reason names its type")
    func categoryReason() throws {
        let expression = try #require(
            Parser.parse(source: "os.Logger.login.error(\"x\")").statements.first?.item.as(ExprSyntax.self)
        )
        let call = try #require(expression.as(FunctionCallExprSyntax.self))
        #expect(CallSiteEffectInferrer.inferenceReason(for: call)
            == "from logger-shaped receiver `Logger.login.error`")
    }

    @Test("not a logger that its type has a name for", arguments: [
        // A value's member is something else that it has.
        "logger.store", "logger.dialog", "self.login",
        // Another type, though one of its words is a logger's.
        "Catalog.shared", "LogStore.shared", "LoginForm.main",
        // A nested type, whose member makes a value: `Logger.Level.info`.
        "Logger.Level", "Log.Event", "Logger.make()", "Logger.all[0]",
    ])
    func notCategories(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).info(\"x\")") == nil)
    }

    @Test("not a logger", arguments: [
        "catalog", "dialog", "backlog", "blog", "changelog", "analog", "prologue", "technology",
        "login", "loginService", "logic", "logo", "logistics",
        "alertDialog", "productCatalog", "Catalog", "CATALOG", "UIDialog", "catalog1", "error_dialog",
        "self.dialog", "store", "_", "$0",
    ])
    func notLoggers(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).info(\"x\")") == nil)
    }

    @Test("a metric", arguments: [
        "counter", "Gauge", "requestMeter", "timer2", "size_recorder", "counterHandler"
    ])
    func metrics(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).record(1)") == .observational)
    }

    @Test("not a metric", arguments: [
        "parameter", "queryParameter", "perimeter", "diameter", "thermometer", "encounter", "parameters"
    ])
    func notMetrics(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).record(1)") == nil)
    }

    @Test("a coder", arguments: [
        "decoder", "JSONDecoder", "jsonDecoder", "BERDecoder", "utf8Decoder", "base64decoder", "decoderPool"
    ])
    func coders(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).decode(data)") == .idempotent)
    }

    @Test("not a coder", arguments: ["autoencoder", "Autoencoder", "transcoder"])
    func notCoders(_ receiver: String) throws {
        #expect(try effect(of: "\(receiver).encode(image)") == nil)
    }
}
