@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// The clock reads that the shared classifier doesn't know, such as `date < .now`. `PurityInferrer`
/// refuted each of them, and the clock refuter had no opinion
/// ([#106](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/106)). A purity oracle may
/// refute too much; this one may not, as it would contradict an honest claim, so half of these pin
/// what is let through.
@Suite("A clock read that the shared classifier doesn't know contradicts @ClockDeterministic")
struct ClockDeterminismUnspelledReadTests {

    /// Finds the first function, in an extension or not.
    private final class FirstFunction: SyntaxVisitor {
        var found: FunctionDeclSyntax?

        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
            if found == nil { found = node }
            return .skipChildren
        }
    }

    private func witness(_ source: String) throws -> AmbientTimeWitness? {
        let finder = FirstFunction(viewMode: .sourceAccurate)
        finder.walk(Parser.parse(source: source))
        return ClockDeterminismRefuter().refutation(for: try #require(finder.found))
    }

    /// The witness for `expression` in a function's body.
    private func witness(in expression: String) throws -> AmbientTimeWitness? {
        try witness("func f() { use(\(expression)) }")
    }

    // MARK: - Reads

    @Test("a read is named as it is written", arguments: [
        ("date < .now", ".now"),
        ("date.distance(to: .now)", ".now"),
        (".now.addingTimeInterval(60)", ".now"),
        (".`now`", ".now"),
        ("queue.asyncAfter(deadline: .now() + 1) {}", ".now"),
        ("start.duration(to: .now)", ".now"),
        ("deadline == .now + 1", ".now"),
        ("deadline == .now - 1", ".now"),
        ("due ?? .now == other", ".now"),
        ("range == .now ..< end", ".now"),
        ("interval = date.timeIntervalSinceNow", "timeIntervalSinceNow"),
        ("interval += date.timeIntervalSinceNow", "timeIntervalSinceNow"),
        ("flag = .now", ".now"),
        ("NSDate.now", "NSDate.now"),
        ("date.timeIntervalSinceNow", "timeIntervalSinceNow"),
        ("-self.due.timeIntervalSinceNow", "timeIntervalSinceNow"),
        ("dates.map(\\.timeIntervalSinceNow)", "timeIntervalSinceNow"),
        ("dates.map(\\.due.timeIntervalSinceNow)", "timeIntervalSinceNow"),
        ("calendar.isDateInToday(date)", "isDateInToday"),
        ("calendar.isDateInYesterday(date)", "isDateInYesterday"),
        ("Calendar.current.isDateInTomorrow(date)", "isDateInTomorrow"),
        ("dates.filter(calendar.isDateInToday)", "isDateInToday"),
        ("isToday = calendar.isDateInToday(date)", "isDateInToday"),
        ("Date.timeIntervalSinceReferenceDate", "Date.timeIntervalSinceReferenceDate"),
        ("Foundation.Date.timeIntervalSinceReferenceDate", "Date.timeIntervalSinceReferenceDate"),
        ("DateInterval()", "DateInterval()"),
        ("Foundation.DateInterval.init()", "DateInterval()"),
        ("NSDate()", "NSDate()"),
        ("NSDate(timeIntervalSinceNow: 60)", "NSDate(timeIntervalSinceNow:)"),
        ("NSDate.init(timeIntervalSinceNow: 60)", "NSDate(timeIntervalSinceNow:)"),
        ("[Date](repeating: .init(timeIntervalSinceNow: 60), count: 2)", ".init(timeIntervalSinceNow:)"),
        ("zone.secondsFromGMT()", "secondsFromGMT"),
        ("zone.isDaylightSavingTime()", "isDaylightSavingTime"),
        ("zone.daylightSavingTimeOffset()", "daylightSavingTimeOffset"),
        ("zone.nextDaylightSavingTimeTransition", "nextDaylightSavingTimeTransition"),
        ("zones.map(\\.nextDaylightSavingTimeTransition)", "nextDaylightSavingTimeTransition"),
        ("date.formatted(.relative(presentation: .named))", "formatted(.relative)"),
        ("date.formatted(.relative(presentation: .named).locale(english))", "formatted(.relative)"),
        ("date.formatted(Date.RelativeFormatStyle(presentation: .named))", "formatted(.relative)"),
        ("date.formatted(Foundation.Date.RelativeFormatStyle().locale(english))", "formatted(.relative)"),
        ("date.formatted(Date.RelativeFormatStyle.init(presentation: .named))", "formatted(.relative)"),
    ])
    func reads(expression: String, marker: String) throws {
        #expect(try witness(in: expression)?.marker == marker, "\(expression)")
        let function = try #require(
            Parser.parse(source: "func f() { use(\(expression)) }").statements.first?.item.as(FunctionDeclSyntax.self)
        )
        // The two answers must not drift apart: what reads the clock can't be pure.
        #expect(PurityInferrer().refutation(for: function) != nil, "\(expression)")
    }

    @Test("a member read without self, in an extension of its type", arguments: [
        ("extension Date { func f() -> Bool { timeIntervalSinceNow < 0 } }", "timeIntervalSinceNow"),
        ("extension Foundation.Date { func f() -> Bool { timeIntervalSinceNow < 0 } }", "timeIntervalSinceNow"),
        ("extension NSDate { func f() -> Bool { timeIntervalSinceNow < 0 } }", "timeIntervalSinceNow"),
        ("extension Date { func f() -> Double { timeIntervalSinceNow.magnitude } }", "timeIntervalSinceNow"),
        ("extension Calendar { func f(_ d: Date) -> Bool { isDateInToday(d) } }", "isDateInToday"),
        ("extension NSCalendar { func f(_ d: Date) -> Bool { isDateInToday(d) } }", "isDateInToday"),
        ("extension Date { func f() -> Date { Self(timeIntervalSinceNow: 60) } }", "Self(timeIntervalSinceNow:)"),
        ("extension Date { func f() -> Date { Self.init(timeIntervalSinceNow: 60) } }", "Self(timeIntervalSinceNow:)"),
        ("extension Date { func f() { self.init(timeIntervalSinceNow: 60) } }", "Self(timeIntervalSinceNow:)"),
        ("extension NSDate { func f() -> Date { Self(timeIntervalSinceNow: 60) } }", "Self(timeIntervalSinceNow:)"),
    ])
    func implicitSelf(source: String, marker: String) throws {
        #expect(try witness(source)?.marker == marker, "\(source)")
    }

    /// The name is on another line than its base in a long chain, and it is the name that reads.
    @Test("the witness is where the name is, or its type or dot when the marker has one", arguments: [
        ("func f() { use(NSDate.now) }", "NSDate.now"),
        ("func f() { use(Date.timeIntervalSinceReferenceDate) }", "Date.timeIntervalSinceReferenceDate"),
        ("func f() { use(date\n    .timeIntervalSinceNow) }", "timeIntervalSinceNow"),
        ("func f() { use(date < .now) }", ".now"),
        ("func f() {\n    NSDate(timeIntervalSinceNow: 1)\n}", "NSDate(timeIntervalSinceNow"),
        ("extension Date { func f() {\n    timeIntervalSinceNow\n} }", "timeIntervalSinceNow"),
        ("func f() { use(DateInterval()) }", "DateInterval()"),
        ("func f() { use(NSDate(timeIntervalSinceNow: 1)) }", "NSDate(timeIntervalSinceNow"),
    ])
    func position(source: String, text: String) throws {
        let offset = try #require(source.range(of: text)).lowerBound.utf16Offset(in: source)
        #expect(try witness(source)?.position == AbsolutePosition(utf8Offset: offset))
    }

    @Test("the claim is contradicted")
    func contradictsTheClaim() throws {
        let source = "@ClockDeterministic func f(_ date: Date) -> Bool { date < .now }"
        let function = try #require(Parser.parse(source: source).statements.first?.item.as(FunctionDeclSyntax.self))
        #expect(ClockDeterminismRefuter().contradictedClaim(in: function)?.marker == ".now")
    }

    // MARK: - Not reads

    @Test("what was handed in, or takes its instant, reads no clock", arguments: [
        "clock.now",
        "now",
        "now.addingTimeInterval(60)",
        "values[\\.now]",
        "date.timeIntervalSince(now)",
        "date.timeIntervalSinceReferenceDate",
        "dates.map(\\.timeIntervalSinceReferenceDate)",
        "Other.Date.timeIntervalSinceReferenceDate",
        "calendar.isDateInWeekend(date)",
        "calendar.isDateInToday(date, now: now)",
        "calendar.isDateInToday(on: date)",
        "calendar.isDateInToday(date) { wait() }",
        "event.timeIntervalSinceNow()",
        ".timeIntervalSinceNow",
        "calendar.isDate(date, inSameDayAs: now)",
        "DateInterval(start: start, end: end)",
        "NSDate(timeIntervalSince1970: 0)",
        "NSDate.self",
        "zone.secondsFromGMT(for: date)",
        "TimeZone(secondsFromGMT: 0)",
        // A method that isn't called takes its instant later.
        "dates.map(zone.secondsFromGMT)",
        "zone.nextDaylightSavingTimeTransition(after: date)",
        "dates.map(zone.nextDaylightSavingTimeTransition(after:))",
        "date.formatted(.iso8601)",
        "duration.formatted(.units(allowed: [.hours]))",
        // Someone's own style, or label.
        "date.formatted(.relative(to: now))",
        "date.formatted(styles.relative(presentation: .named))",
        "date.formatted(as: .relative(presentation: .named))",
        "date.formatted(Other.RelativeFormatStyle(presentation: .named))",
        "formatted(.relative(presentation: .named))",
        // The settings are read, not the clock.
        "date.formatted()",
        "Calendar.current",
        "Locale.autoupdatingCurrent",
        // A fresh identity, which has nothing to do with the time.
        "NSUUID()",
        // Names in this package, or an argument's label, are no members of a date.
        "timeIntervalSinceNow",
        "isDateInToday(date)",
        "schedule(timeIntervalSinceNow: 60)",
        "Job.init(timeIntervalSinceNow: 60)",
        "Self(timeIntervalSinceNow: 60)",
        ".after(timeIntervalSinceNow: 60)",
        ".init(timeIntervalSinceNow: 60, tolerance: 5)",
        // An enum's case that carries a value, or that something is compared with.
        "run(.now(delay))",
        "run(.now { wait() })",
        "strategy == .now",
        "isReady && strategy != .now",
        ".now == strategy",
        // What is written to is no member of the library's.
        "day.isDateInToday = calendar.isDate(date, inSameDayAs: now)",
        "self.timeIntervalSinceNow = 5",
        "event.timeIntervalSinceNow += 5",
        "update(&day.isDateInToday)",
    ])
    func notReads(expression: String) throws {
        #expect(try witness(in: expression) == nil, "\(expression)")
    }

    /// A consumer may fold the operators first, with swift-syntax's `OperatorTable`. The parser doesn't.
    @Test("an operator means the same in a folded tree")
    func foldedOperators() throws {
        func operand(_ source: String) throws -> ExprSyntax {
            try #require(Parser.parse(source: source).statements.first?.item.as(ExprSyntax.self)).detached
        }
        func witness(_ left: String, _ name: String, _ right: String) throws -> AmbientTimeWitness? {
            let written = name == "="
                ? ExprSyntax(AssignmentExprSyntax())
                : ExprSyntax(BinaryOperatorExprSyntax(operator: .binaryOperator(name)))
            let infix = InfixOperatorExprSyntax(
                leftOperand: try operand(left), operator: written, rightOperand: try operand(right)
            )
            var function = try #require(
                Parser.parse(source: "func f() {}").statements.first?.item.as(FunctionDeclSyntax.self)
            )
            function.body = CodeBlockSyntax(statements: [CodeBlockItemSyntax(item: .expr(ExprSyntax(infix)))])
            return ClockDeterminismRefuter().refutation(for: function)
        }
        #expect(try witness("date", "<", ".now")?.marker == ".now")
        #expect(try witness("strategy", "==", ".now") == nil)
        #expect(try witness("x", "=", "date.timeIntervalSinceNow")?.marker == "timeIntervalSinceNow")
        #expect(try witness("x", "+=", "date.timeIntervalSinceNow")?.marker == "timeIntervalSinceNow")
        #expect(try witness("event.timeIntervalSinceNow", "=", "5") == nil)
        #expect(try witness("event.timeIntervalSinceNow", "+=", "5") == nil)
    }

    /// SwiftNIO's `SelectorStrategy` has a case `now`. A pattern names a case, and reads nothing.
    @Test("a case in a pattern isn't a read", arguments: [
        "switch strategy { case .now: poll() default: wait() }",
        "switch strategy { case .block, .now: poll() default: wait() }",
        "switch (strategy, count) { case (.now, 0): poll() default: wait() }",
        "switch strategy { case .now?: poll() default: wait() }",
        "switch strategy { case .some(.now): poll() default: wait() }",
        "if case .now = strategy { poll() }",
        "for case .now in strategies { poll() }",
        "do { try poll() } catch .now { wait() }",
    ])
    func casePatterns(body: String) throws {
        #expect(try witness("func f() { \(body) }") == nil, "\(body)")
    }

    @Test("a read beside a pattern, or in a range that is one, still counts", arguments: [
        "switch date { case ..<(.now): expire() default: wait() }",
        "switch state { case .due(let date) where date < .now: expire() default: wait() }",
        "switch strategy { case .now: run(at: .now) default: wait() }",
        "switch date { case before(.now): expire() default: wait() }",
    ])
    func besidePatterns(body: String) throws {
        #expect(try witness("func f() { \(body) }")?.marker == ".now", "\(body)")
    }

    @Test("a local, or a member of another type, isn't the date's", arguments: [
        """
        extension Date {
            func f(_ now: Date) -> Bool {
                let timeIntervalSinceNow = timeIntervalSince(now)
                return timeIntervalSinceNow < 0
            }
        }
        """,
        "extension Date { func f(timeIntervalSinceNow: Double) -> Bool { timeIntervalSinceNow < 0 } }",
        "func f(timeIntervalSinceNow: Double) -> Double { timeIntervalSinceNow.magnitude }",
        "extension Date { func f(_ now: Date) -> Bool { timeIntervalSinceNow(now) < 0 } }",
        "extension Calendar { func f(_ d: Date, now: Date) -> Bool { isDateInToday(d, now: now) } }",
        "extension Job { func f() -> Bool { timeIntervalSinceNow < 0 } }",
        "extension Other.Date { func f() -> Bool { timeIntervalSinceNow < 0 } }",
        "extension Date { struct Job { func f() -> Bool { timeIntervalSinceNow < 0 } } }",
        "extension Date { final class Job { func f() -> Bool { timeIntervalSinceNow < 0 } } }",
        "extension Date { enum Job { func f() -> Bool { timeIntervalSinceNow < 0 } } }",
        "extension Date { actor Job { func f() -> Bool { timeIntervalSinceNow < 0 } } }",
        "extension Date { protocol Job { func f() -> Bool { timeIntervalSinceNow < 0 } } }",
        "extension Job { func f() -> Job { Self(timeIntervalSinceNow: 60) } }",
        "extension Calendar { func f(_ days: [Day]) -> [Day] { days.filter(\\.isDateInToday) } }",
    ])
    func shadowed(source: String) throws {
        #expect(try witness(source) == nil, "\(source)")
    }
}
