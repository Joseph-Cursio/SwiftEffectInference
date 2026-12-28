@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// `` `print` `` and `print` are one name to Swift, and a token's text keeps the backticks. Every
/// pass that refutes a body compared that text, so `` `print`("hi") `` was judged `.pure`: the
/// verdict every consumer trusts, for the price of two characters (#38).
///
/// Most of these ask the same question twice, with the backticks and without, and expect the same
/// reason: the spelling must change neither the verdict nor the witness.
@Suite("A name in backticks is the same name")
struct BacktickedNameTests: ConstructionTesting {

    private func refutation(_ source: String) throws -> String? {
        let tree = Parser.parse(source: source)
        try #require(!tree.hasError, "\(source)")
        let function = try #require(
            tree.statements.lazy.compactMap { $0.item.as(FunctionDeclSyntax.self) }.first
        )
        return PurityInferrer().refutation(for: function)?.description
    }

    private func expectSameRefutation(_ source: String) throws {
        let plain = try #require(try refutation(source.filter { $0 != "`" }), "refuted without backticks: \(source)")
        #expect(try refutation(source) == plain, "\(source)")
    }

    @Test("a marker refutes, for the same reason", arguments: [
        "func f() { `print`(\"hi\") }",
        "func f() { `NSLog`(\"hi\") }",
        "func f() { `posix_spawn`(nil, \"/bin/ls\", nil, nil, nil, nil) }",
        "func f() -> Bool { `FileManager`.default.fileExists(atPath: \"/\") }",
        "func f() -> Double { `Date`().timeIntervalSince1970 }",
        "func f() -> String { `UUID`().uuidString }",
        "func f() -> Int { Int.`random`(in: 1...6) }",
        "func f(_ ds: [Date]) -> [Double] { ds.map(\\.`timeIntervalSinceNow`) }",
        "func f(at d: Date = `Date`()) -> Date { d }",
    ])
    func marker(source: String) throws { try expectSameRefutation(source) }

    @Test("a marker read from its position refutes, for the same reason", arguments: [
        "func f(_ d: Date) -> Bool { d < .`now` }",
        "func f() -> Int { `Calendar`.current.firstWeekday }",
        "func f() -> Int { Calendar.`current`.firstWeekday }",
        "func f() -> TimeInterval { `DateInterval`().duration }",
        "func f() -> NSDate { `NSDate`.`now` as NSDate }",
        "func f(_ z: TimeZone) -> Int { z.`secondsFromGMT`() }",
        "func f(_ n: Int) -> String { n.`formatted`() }",
    ])
    func positionedMarker(source: String) throws { try expectSameRefutation(source) }

    @Test("a source only the classifier knows refutes, for the same reason", arguments: [
        "func f() -> ContinuousClock.Instant { `ContinuousClock`().now }",
        "func f() -> UInt64 { `mach_absolute_time`() }",
        "func f() -> DispatchTime { `DispatchTime`.`now`() }",
        "func f() -> Locale { `Locale`.`current` }",
    ])
    func classifierSource(source: String) throws { try expectSameRefutation(source) }

    @Test("a file read and a trap refute, for the same reason", arguments: [
        "func f(_ u: URL) -> String { (try? `String`(contentsOf: u)) ?? \"\" }",
        "func f(_ u: URL) -> Data? { try? Data(`contentsOf`: u) }",
        "func f() -> Int { `fatalError`(\"no\") }",
        "func f(_ n: Int) -> Int { `precondition`(n > 0); return n }",
    ])
    func readOrTrap(source: String) throws { try expectSameRefutation(source) }

    @Test("what isn't a marker without backticks isn't one with them", arguments: [
        // Text, not code.
        "func f() -> String { \"`print`\" }",
        // A raw identifier is a name of its own, whatever words it holds.
        "func f() -> Int { let `print now` = 1; return `print now` }",
        "func f(_ rows: [Row]) -> [Int] { rows.map(\\.`random`) }",
        "func f(_ `now`: Date) -> Date { `now` }",
        // The type alone reads nothing (#30).
        "func f() -> Int { let d: [`Date`: Int] = [:]; return d.count }",
        "func f() -> Int { let d: [Foundation.`Date`: Int] = [:]; return d.count }",
    ])
    func control(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    @Test("an injection seam's label in backticks still names the seam")
    func injectedLabel() throws {
        let source = "func f() async throws { try await Task.sleep(for: .seconds(1), `clock`: clock) }"
        let tokens = Parser.parse(source: source).tokens(viewMode: .sourceAccurate)
        let sleep = try #require(tokens.first { $0.text == "sleep" })
        let call = try #require(sleep.parent?.parent?.parent?.as(FunctionCallExprSyntax.self))
        #expect(NondeterminismSources.source(of: call) == nil)
    }

    @Test("a system clock in backticks is still the system's", arguments: [
        ".`continuous`", "`ContinuousClock`.continuous",
    ])
    func systemClock(clock: String) throws {
        let source = "func f() { Task { try await Task.sleep(for: .seconds(1), `clock`: \(clock)) } }"
        #expect(try refutation(source)?.description.contains("Task.sleep") == true)
    }

    @Test("a construction refutes, wherever the backticks are", arguments: [
        ("Rec", "`Rec`(title: t)"),
        // `Rec` without backticks elsewhere in the body, so more than the pre-filter has to see it.
        ("Rec", "{ let r: Rec = `Rec`(title: t); return r }()"),
        ("`Rec`", "Rec(title: t)"),
        ("`Rec`", "`Rec`(title: t)"),
        ("Rec", "Rec(`title`: t)"),
    ])
    func construction(declared: String, body: String) throws {
        let source = """
        struct \(declared) { let id = UUID(); let title: String }
        func make(_ t: String) -> Rec { \(body) }
        """
        let found = try #require(try constructionRefutation(of: "make", in: [source]))
        #expect(found.description.contains("constructs `Rec`"), "\(found)")
    }

    @Test("a type whose name needs backticks where it is declared is found where it doesn't")
    func escapedNestedType() throws {
        let source = """
        struct Event {
            struct `Type` { let id = UUID() }
            static func inside() -> Any { `Type`() }
        }
        extension Event.`Type` { func again() -> Any { Self() } }
        func outside() -> Any { Event.`Type`() }
        """
        #expect(try constructionRefuted("inside", in: source))
        #expect(try constructionRefuted("again", in: source))
        #expect(try constructionRefuted("outside", in: source))
    }

    @Test("a property declared in backticks gives a base-less .init its type")
    func escapedPropertyContext() throws {
        let source = """
        struct Rec { let id = UUID() }
        struct Box {
            var `default`: Rec?
            mutating func reset() { self.default = .init() }
        }
        """
        #expect(try constructionRefuted("reset", in: source))
    }

    @Test("a local in backticks still hides the property of its name")
    func escapedLocalShadows() throws {
        let source = """
        struct Rec { let id = UUID() }
        struct Plain { init() {} }
        struct Box {
            var item: Rec
            func make() -> Plain { var `item`: Plain; item = .init(); return item }
        }
        """
        #expect(try constructionRefuted("make", in: source) == false)
    }

    @Test("a typealias and an omitted default are followed through backticks")
    func aliasAndOmittedDefault() throws {
        let source = """
        struct Rec { init(`for` name: String, id: UUID = UUID()) {} }
        typealias `Entry` = Rec
        func omits() -> Any { Entry(for: "x") }
        func passes(_ id: UUID) -> Any { `Entry`(for: "x", `id`: id) }
        """
        #expect(try constructionRefuted("omits", in: source))
        #expect(try constructionRefuted("passes", in: source) == false)
    }

    @Test("a type named by a raw identifier is a type, under its own name only")
    func rawIdentifierType() throws {
        let source = """
        struct `Big Rec` { let id = UUID() }
        struct Big { struct Rec {} }
        func raw() -> Any { `Big Rec`() }
        func plain() -> Any { Big.Rec() }
        """
        #expect(try constructionRefuted("raw", in: source))
        #expect(try constructionRefuted("plain", in: source) == false)
    }
}
