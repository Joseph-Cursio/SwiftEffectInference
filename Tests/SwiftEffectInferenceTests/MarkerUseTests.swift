@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

private final class FunctionCollector: SyntaxVisitor {
    private(set) var functions: [FunctionDeclSyntax] = []

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        functions.append(node)
        return .visitChildren
    }
}

private final class BodyFinder: SyntaxVisitor {
    private(set) var closure: ClosureExprSyntax?
    private(set) var getter: AccessorBlockSyntax?

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        closure = node
        return .visitChildren
    }

    override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
        getter = node
        return .visitChildren
    }
}

/// Names that no marker list had, so that a function which prints with `debugPrint`, shuffles in
/// place or reads the environment was judged pure
/// ([#70](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/70)).
///
/// `markers.feature` has a row for each name. These are the edges of the names that count only in a
/// certain form, which `MarkerUses` recognises.
@Suite("Names that refute only in the form that has the effect")
struct MarkerUseTests {

    private func function(_ source: String) throws -> FunctionDeclSyntax {
        let collector = FunctionCollector(viewMode: .sourceAccurate)
        collector.walk(Parser.parse(source: source))
        return try #require(collector.functions.first { $0.name.text == "f" })
    }

    private func refutation(_ source: String) throws -> PurityRefutation? {
        PurityInferrer().refutation(for: try function(source))
    }

    // MARK: - Calls of free functions

    @Test("A library function called by its name, or behind its module", arguments: [
        ("puts", "puts(text)"),
        ("puts", "Glibc.puts(text)"),
        ("unlink", "_ = Darwin.unlink(path)"),
        ("unlink", "paths.forEach { unlink($0) }"),
        ("unlink", "`unlink`(path)"),
        ("sleep", "Foundation.sleep(1)"),
        ("dump", "dump(value, to: &output)"),
        ("dump", "var output = StandardError(); dump(value, to: &output)"),
        ("dump", "dump(value, name: nil, indent: 2, maxDepth: 1, maxItems: 3)"),
        ("dump", "Swift.dump(value)"),
        ("readLine", "while let line = readLine() { use(line) }"),
        ("readLine", "use(Swift.readLine(strippingNewline: true))"),
    ])
    func sideEffectCall(marker: String, statement: String) throws {
        #expect(try refutation("func f() { \(statement) }") == .sideEffectMarker(marker), "\(statement)")
    }

    @Test("A clock or random source called by its name, or behind its module", arguments: [
        ("time()", "use(time(nil))"),
        ("time()", "var now = time_t(); time(&now)"),
        ("time()", "let time = time(nil); use(time)"),
        ("time()", "use(Darwin.time(nil))"),
        ("rand()", "use(rand() % 6)"),
        ("rand()", "use(Glibc.rand())"),
    ])
    func nondeterministicCall(marker: String, statement: String) throws {
        #expect(try refutation("func f() { \(statement) }") == .nondeterministicMarker(marker), "\(statement)")
    }

    @Test("Another function, or another shape of call", arguments: [
        "func f(_ log: Log) { log.puts(\"x\") }",
        "func f(_ node: Node) { node.unlink() }",
        "func f(_ node: Node) { node.dump(0) }",
        "func f() -> String { dump(decorator: \"-\") }",
        "func f(_ node: Node) -> String { dump(node, decorator: \"-\") }",
        "func f() -> String { dump() }",
        "func f() { dump(1, 2) }",
        "func f() -> Int { time(for: nil) }",
        "func f() -> String { dump(node) { $0.name } }",
        "func f(_ clock: TestClock) { clock.sleep(1) }",
        "func f() -> Int { sleep(for: 8) }",
        "func f(_ hours: Int) -> Int { time(hours) }",
        "func f() -> Int { time() }",
        "func f() -> Int { rand(6) }",
        "func f(_ reader: Reader) -> String? { reader.readLine() }",
        "func f(_ text: String) -> String? { readLine(from: text) }",
        "func f(_ runner: Runner) { runner.run(sleep: sleep) }",
        "func f(_ entry: Entry) -> Int { entry.time }",
    ])
    func anotherFunction(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    // MARK: - Writing to a given stream

    /// How a description is built up. `print` counts even so, as it always has.
    @Test("dump and debugPrint into a string or the caller's stream write nowhere else", arguments: [
        "func f(_ x: Int) -> String { var out = \"\"; debugPrint(x, terminator: \"\", to: &out); return out }",
        "func f(_ x: Int) -> String { var out = \"\"; dump(x, to: &out); return out }",
        "func f(_ x: Int, into out: inout String) { Swift.debugPrint(x, to: &out) }",
        "func f(_ x: Int) -> String { var out = String(); dump(x, to: &out); return out }",
        "func f(_ x: Int) -> String { var out: String = start(); dump(x, to: &out); return out }",
        "func f<Stream: TextOutputStream>(_ x: Int, to out: inout Stream) { dump(x, to: &out) }",
        "func f(_ log: Box<String>, _ x: Int) { log.change { dump(x, to: &$0) } }",
    ])
    func writesToString(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    @Test("Any other debugPrint prints", arguments: [
        "debugPrint(value, to: &standardError)", "debugPrint(value, to: &self.log)", "Swift.debugPrint(value)",
        "var output = StandardError(); debugPrint(value, to: &output)",
        "values.forEach { debugPrint($0) }", "values.forEach(debugPrint)", "debugPrint()", "console.debugPrint(value)",
    ])
    func debugPrints(statement: String) throws {
        #expect(try refutation("func f() { \(statement) }") == .sideEffectMarker("debugPrint"), "\(statement)")
    }

    @Test("A string that the type keeps isn't the function's own")
    func writesToProperty() throws {
        let source = "struct Log { var text = \"\"\nmutating func f() { debugPrint(1, to: &text) } }"
        #expect(try refutation(source) == .sideEffectMarker("debugPrint"))
    }

    @Test("debugPrint as a label or in a key path is another name", arguments: [
        "func f() { show(debugPrint: true) }", "func f(_ rows: [Row]) -> [Bool] { rows.map(\\.debugPrint) }",
    ])
    func debugPrintNamesSomethingElse(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    // MARK: - The file's own functions

    @Test("A name the code around the call declares is that declaration", arguments: [
        "func f(_ sleep: (Int) -> Void) { sleep(1) }",
        "func f() -> Int { let rand = { 4 }; return rand() }",
        "func f() -> Int { func rand() -> Int { 4 }; return rand() }",
        "struct Tree { func dump(_ depth: Int) {} }\nextension Tree { func f() { dump(1) } }",
        "extension Kit.Tree { func dump(_ depth: Int) {} }\nextension Kit.Tree { func f() { dump(1) } }",
        "func outer() { struct Tree { func dump(_ depth: Int) {}\nfunc f() { dump(1) } } }",
        "struct Tree { func f() { dump(self) }\nfunc dump(_ tree: Tree) {} }",
        "extension Tree { func f() { dump(self) }\nstatic func dump(_ tree: Tree) {} }",
        "struct Job { let sleep: (Int) -> Void\nfunc f() { sleep(1) } }",
        "enum Tree { static func dump(_ value: Int) {}\nstruct Leaf { func f() { dump(1) } } }",
        "extension Deck { mutating func shuffle() {}\nmutating func f() { shuffle() } }",
        "extension Deck { mutating func shuffle() {}\nmutating func f() { self.shuffle() } }",
        "enum Step { case sleep(Int)\nstatic func f() -> Step { sleep(1) } }",
        "extension Deck where Card == Int { mutating func shuffle() {}\nmutating func f() { shuffle() } }",
        "struct Deck { let shuffle: () -> Void\nfunc f() { shuffle() } }",
    ])
    func ownFunction(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    /// Swift takes the library's function there as well.
    @Test("A declaration the call can't see, or a module in front, leaves it the library's", arguments: [
        "struct Tree { func dump(_ depth: Int) {} }\nfunc f() { dump(1) }",
        "struct Tree { func dump(_ depth: Int) {}\nfunc f() { Swift.dump(1) } }",
        "func f() { if true { func dump(_ value: Int) {} }; dump(1) }",
        "struct Kit { struct Tree { func dump(_ depth: Int) {} } }\nextension Tree { func f() { dump(1) } }",
        "func dump(_ tree: Tree) { dump(tree.root) }\nfunc f() { dump(1) }",
    ])
    func unreachableOwnFunction(source: String) throws {
        #expect(try refutation(source) == .sideEffectMarker("dump"), "\(source)")
    }

    // MARK: - Members

    @Test("A member that reads the process, behind the type or its module", arguments: [
        ("ProcessInfo.processInfo", "use(Foundation.ProcessInfo.processInfo.arguments)"),
        ("ProcessInfo.processInfo", "let info = ProcessInfo.processInfo; use(info.hostName)"),
        ("ProcessInfo()", "use(ProcessInfo.init().hostName)"),
        (".processInfo", "let info: ProcessInfo = .processInfo; use(info.hostName)"),
        ("Bundle.main", "use(Foundation.Bundle.main)"),
        ("Bundle.main", "use(NSLocalizedString(\"title\", bundle: .main))"),
        ("Bundle.main", "bundles.append(contentsOf: [Bundle.main])"),
        ("CommandLine.arguments", "use(Swift.CommandLine.arguments)"),
        ("CommandLine.argc", "use(CommandLine.argc)"),
        ("CommandLine.unsafeArgv", "use(CommandLine.unsafeArgv)"),
    ])
    func ambientMember(marker: String, statement: String) throws {
        #expect(try refutation("func f() { \(statement) }") == .nondeterministicMarker(marker), "\(statement)")
    }

    @Test("Another member of the type, or the same member of another", arguments: [
        "func f(_ info: ProcessInfo) -> String { info.processName }",
        "func f(_ row: Row) -> String { row.processInfo.name }",
        "func f() -> ProcessInfo.ActivityOptions { ProcessInfo.ActivityOptions.background }",
        "func f(_ screens: Screens) -> Screen { screens.main }",
        "func f() -> Int { main }",
        "func f() { show(.main) }",
        "func f() { show(on: .main) }",
        "func f(_ url: URL) -> Bundle? { Bundle(url: url) }",
        "func f(_ call: Call) -> Int { call.arguments.count }",
        "func f(_ plan: Plan) -> [String] { Plan.CommandLine.arguments }",
        "func f(_ item: Item) -> Bool { if case .processInfo = item { return true }; return false }",
        "func f(_ pool: Pool) { pool.Thread.sleep(1) }",
    ])
    func anotherMember(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    @Test("Thread.sleep, with either argument", arguments: [
        "Thread.sleep(forTimeInterval: 1)", "Thread.sleep(until: due)", "Foundation.Thread.sleep(until: due)",
    ])
    func threadSleep(statement: String) throws {
        #expect(try refutation("func f(_ due: Due) { \(statement) }") == .sideEffectMarker("Thread.sleep"))
    }

    // MARK: - Shuffling in place

    @Test("shuffle() draws from the system's generator", arguments: [
        "func f(_ cards: [Int]) -> [Int] { var deck = cards; deck.shuffle(); return deck }",
        "func f(_ deck: inout Deck?) { deck?.shuffle() }",
        "func f(_ game: inout Game) { game.decks[0].shuffle() }",
        "extension Array { mutating func f() { shuffle() } }",
        "extension Array { mutating func f() { self.shuffle() } }",
        "extension Array { mutating func shuffle(seed: Int) {}\nmutating func f() { shuffle() } }",
        "extension Array where Element == Card { mutating func shuffle() {} }\n"
            + "extension Array { mutating func f() { shuffle() } }",
        "struct Deck { var cards = [1]\nmutating func shuffle() {}\nmutating func f() { cards.shuffle() } }",
        "func f(_ deck: inout Deck) { let shuffle = 1; use(shuffle); deck.shuffle() }",
    ])
    func shuffle(source: String) throws {
        #expect(try refutation(source) == .nondeterministicMarker("shuffle()"), "\(source)")
    }

    @Test("A shuffle that is given its generator, or isn't one", arguments: [
        "func f(_ deck: inout [Int], _ dice: inout Seeded) { deck.shuffle(using: &dice) }",
        "func f(_ player: Player) -> Bool { player.shuffle }",
        "func f(_ player: Player) { player.shuffle { $0 } }",
        "func f() -> Move { .shuffle() }",
    ])
    func anotherShuffle(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    // MARK: - Loggers

    @Test("A logger that is made and written to in the same body", arguments: [
        "Logger().info(\"x\")", "Logger(subsystem: \"shop\", category: \"cart\").log(level: .debug, \"x\")",
        "os.Logger().fault(\"x\")", "OSLog.Logger().info(\"x\")", "Logging.Logger(label: \"shop\").critical(\"x\")",
        "Logger.init().trace(\"x\")",
        "let log = Logger(label: \"shop\"); log.info(\"x\")", "var log = os.Logger(); save { log.error(\"x\") }",
    ])
    func logger(statement: String) throws {
        #expect(try refutation("func f() { \(statement) }") == .sideEffectMarker("Logger"), "\(statement)")
    }

    @Test("A logger that is only made or asked about", arguments: [
        "func f() -> Logger { Logger(label: \"shop\") }",
        "func f() -> Level { Logger(label: \"shop\").logLevel }",
        "func f() -> Logger.Level { Logger.Level.info }",
        "func f() -> Log { Logger(label: \"shop\").info }",
        "func f() -> Logger { Logger(label: \"shop\").named(\"cart\") }",
        "func f() { Other.Logger().info(\"x\") }",
        "func f() -> Level { let log = Logger(label: \"shop\"); return log.logLevel }",
        "func f(_ app: App) { let log = Logger(label: \"shop\"); app.log.info(\"x\"); app.use(log) }",
        "func f(_ log: Logger) { log.info(\"x\") }",
        "func f(_ app: App) { let notice = Logger(label: \"shop\"); app.notice(\"x\"); app.use(notice) }",
    ])
    func loggerNotWrittenTo(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    // MARK: - Where else a marker is looked for

    @Test("A closure and a getter are asked the same")
    func closureAndGetter() throws {
        let source = "let deal = { (deck: inout [Int]) in deck.shuffle() }\nvar home: String { NSHomeDirectory() }"
        let finder = BodyFinder(viewMode: .sourceAccurate)
        finder.walk(Parser.parse(source: source))
        let inferrer = PurityInferrer()
        #expect(inferrer.refutation(for: try #require(finder.closure)) == .nondeterministicMarker("shuffle()"))
        #expect(inferrer.refutation(for: try #require(finder.getter)) == .nondeterministicMarker("NSHomeDirectory"))
    }

    @Test("Making a type whose default reads the process refutes")
    func construction() throws {
        let source = "struct Run { let host = ProcessInfo.processInfo.hostName }\nfunc f() -> Run { Run() }"
        let facts = ConstructionFacts.build(from: [Parser.parse(source: source)])
        #expect(PurityInferrer(constructionFacts: facts).refutation(for: try function(source)) == .refutingConstruction(
            type: "Run", via: .storedProperty("host"), cause: .nondeterministicMarker("ProcessInfo.processInfo")
        ))
    }
}
