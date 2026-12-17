@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// A `.current` written without a base, in a body (#42). The contextual type supplies `Calendar`,
/// `Locale` or `TimeZone` as it supplies `Date` for `.now`, and often spells it nowhere: neither
/// `f.locale = .current` nor an argument says which type's `current` it is.
@Suite("A base-less .current in a body")
struct BaseLessCurrentPurityTests: ConstructionTesting {

    private func refutation(_ source: String) throws -> PurityRefutation? {
        let function = try #require(
            Parser.parse(source: source).statements.lazy.compactMap { $0.item.as(FunctionDeclSyntax.self) }.first
        )
        return PurityInferrer().refutation(for: function)
    }

    /// No `Date` is written in any of these bodies, so nothing else refutes them.
    @Test("a base-less .current reads the ambient settings", arguments: [
        "func calendar() -> Calendar { .current }",
        "func locale() -> Locale { return .current }",
        "func zone() -> TimeZone { .current }",
        "func cal() -> NSCalendar { .current }",
        "func same(_ a: Date, _ b: Date) -> Bool { let c: Calendar = .current; return c.isDate(a, inSameDayAs: b) }",
        "func fmt(_ f: NumberFormatter, _ n: Double) -> String? { f.locale = .current; return f.string(for: n) }",
        "func label(_ n: Int) -> String { describe(n, in: .current) }",
        "func names(_ xs: [Int]) -> [String] { xs.map { describe($0, in: .current) } }",
        // A marker anywhere in the body counts, a nested function's default included.
        "func level() -> Int { func inner(env: Environment = .current) -> Int { 0 }; return inner() }",
    ])
    func baseLessCurrent(source: String) throws {
        #expect(try refutation(source) == .nondeterministicMarker(".current"), "\(source)")
    }

    /// A closure in a default is a body: no type is put in front of what it returns.
    @Test("a closure in a default reads .current as a body does")
    func closureInDefault() throws {
        let source = "func level(make: () -> Calendar = { .current }) -> Int { 0 }"
        #expect(try refutation(source) == .refutingDefaultArgument(
            parameter: "make", cause: .nondeterministicMarker(".current")
        ))
    }

    /// A member with a base is the classifier's or `ambientCurrentTypes`', a name or a key path
    /// component called `current` reads no static property, and a `case` pattern matches an enum's
    /// case.
    @Test("a current that is not a base-less member", arguments: [
        "func level(_ config: Configuration) -> Int { config.current.level }",
        "func level(current: Int) -> Int { current + 1 }",
        "func levels(_ xs: [Configuration]) -> [Int] { xs.map(\\.current) }",
        "func seed(_ arm: Arm) -> Int { switch arm { case .current: 1; case .kit: 2 } }",
        "func seed(_ arm: Arm) -> Int { if case .current(let n) = arm { return n }; return 0 }",
    ])
    func notBaseLess(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }

    // MARK: - A default judged with its type

    /// A stored property's default is judged with its annotation in front, as a parameter's is,
    /// so the witness names the type, and another type's `.current` is not a setting.
    @Test("a stored property's .current is read with its declared type")
    func storedDefault() throws {
        let witness = try constructionRefutation(
            of: "make",
            in: ["struct Clock { var calendar: Calendar = .current }\nfunc make() -> Clock { Clock() }"]
        )
        #expect(witness == .refutingConstruction(
            type: "Clock", via: .storedProperty("calendar"), cause: .nondeterministicMarker("Calendar.current")
        ))
        #expect(try constructionRefuted(
            "make", in: "struct Job { var env: Environment = .current }\nfunc make() -> Job { Job() }"
        ) == false)
    }
}
