@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// A clock, a random source, an identity or an ambient setting is the same read with its module,
/// `.init` or `.self` written out. Only the bare name was matched, so `Swift.ContinuousClock()` made a
/// function `.pure` where `ContinuousClock()` refuted it.
@Suite("Nondeterminism behind a module name or an .init")
struct QualifiedNondeterminismTests {

    /// The first source in `source`, calls and member accesses both asked, as the consumers ask them.
    private func firstSource(in source: String) -> NondeterminismSource? {
        let checker = NondeterminismChecker()
        checker.walk(Parser.parse(source: source))
        return checker.source
    }

    private func refutation(_ source: String) throws -> PurityRefutation? {
        let function = try #require(
            Parser.parse(source: source).statements.lazy.compactMap { $0.item.as(FunctionDeclSyntax.self) }.first
        )
        return PurityInferrer().refutation(for: function)
    }

    // MARK: - The classifier

    @Test("a time source keeps its kind and marker however it is spelled", arguments: [
        ("Swift.ContinuousClock()", NondeterminismSource.Kind.clockAcquisition, "ContinuousClock()"),
        ("_Concurrency.SuspendingClock()", .clockAcquisition, "SuspendingClock()"),
        ("ContinuousClock.init()", .clockAcquisition, "ContinuousClock()"),
        ("ContinuousClock.self.init()", .clockAcquisition, "ContinuousClock()"),
        ("Swift.ContinuousClock.init()", .clockAcquisition, "ContinuousClock()"),
        ("`Swift`.`ContinuousClock`()", .clockAcquisition, "ContinuousClock()"),
        ("Swift.ContinuousClock.now", .clockAcquisition, "ContinuousClock.now"),
        ("ContinuousClock.self.now", .clockAcquisition, "ContinuousClock.now"),
        ("_Concurrency.Task.sleep(for: .seconds(1))", .timedSuspension, "Task.sleep"),
        ("Swift.Task.sleep(nanoseconds: 1)", .timedSuspension, "Task.sleep"),
        ("Task<Never, Never>.sleep(nanoseconds: 1)", .timedSuspension, "Task.sleep"),
        ("Task.sleep(for: .seconds(1), clock: Swift.ContinuousClock.continuous)", .timedSuspension, "Task.sleep"),
        ("Task.sleep(for: .zero, clock: _Concurrency.SuspendingClock.suspending)", .timedSuspension, "Task.sleep"),
        ("Task.sleep(for: .seconds(1), clock: ContinuousClock.self.continuous)", .timedSuspension, "Task.sleep"),
        ("Foundation.Date()", .wallClockNow, "Date()"),
        ("FoundationEssentials.Date()", .wallClockNow, "Date()"),
        ("Date.init()", .wallClockNow, "Date()"),
        ("Foundation.Date.now", .wallClockNow, "Date.now"),
        ("Foundation.Date(timeIntervalSinceNow: 60)", .wallClockOffset, "Date(timeIntervalSinceNow:)"),
        ("Date.init(timeIntervalSinceNow: 60)", .wallClockOffset, "Date(timeIntervalSinceNow:)"),
        ("CoreFoundation.CFAbsoluteTimeGetCurrent()", .wallClockNow, "CFAbsoluteTimeGetCurrent()"),
        ("Foundation.CFAbsoluteTimeGetCurrent()", .wallClockNow, "CFAbsoluteTimeGetCurrent()"),
        ("Dispatch.DispatchTime.now()", .monotonicClock, "DispatchTime.now"),
        ("Foundation.DispatchWallTime.now()", .monotonicClock, "DispatchWallTime.now"),
        ("Darwin.mach_absolute_time()", .monotonicClock, "mach_absolute_time()"),
        ("Glibc.clock_gettime(CLOCK_MONOTONIC, &ts)", .monotonicClock, "clock_gettime()"),
        ("Foundation.gettimeofday(&tv, nil)", .monotonicClock, "gettimeofday()"),
    ])
    func qualifiedTimeSources(expression: String, kind: NondeterminismSource.Kind, marker: String) {
        let found = firstSource(in: "let value = " + expression)
        #expect(found?.kind == kind, "\(expression)")
        #expect(found?.marker == marker, "\(expression)")
    }

    @Test("the other kinds keep theirs too", arguments: [
        ("Foundation.UUID()", NondeterminismSource.Kind.identity, "UUID()"),
        ("UUID.init()", .identity, "UUID()"),
        ("Foundation.arc4random()", .randomness, "arc4random()"),
        ("Darwin.arc4random_uniform(6)", .randomness, "arc4random_uniform()"),
        ("Foundation.Locale.current", .ambientEnvironment, "Locale.current"),
        ("Foundation.TimeZone.current", .ambientEnvironment, "TimeZone.current"),
        ("Locale.self.current", .ambientEnvironment, "Locale.current"),
    ])
    func qualifiedOtherSources(expression: String, kind: NondeterminismSource.Kind, marker: String) {
        let found = firstSource(in: "let value = " + expression)
        #expect(found?.kind == kind, "\(expression)")
        #expect(found?.marker == marker, "\(expression)")
    }

    /// A diagnostic points at the whole expression, so the module is inside it.
    @Test("a qualified source is located at its module", arguments: [
        "Swift.ContinuousClock()", "ContinuousClock.init()", "Dispatch.DispatchTime.now()",
        "Darwin.mach_absolute_time()", "Foundation.Locale.current", "_Concurrency.Task.sleep(for: .seconds(1))",
    ])
    func qualifiedPosition(expression: String) {
        let prefix = "let value = /* trivia */ "
        #expect(firstSource(in: prefix + expression)?.position == AbsolutePosition(utf8Offset: prefix.utf8.count))
    }

    /// The rest of the library's clock question is asked of the same classifier.
    @Test("a qualified clock contradicts @ClockDeterministic", arguments: [
        ("Swift.ContinuousClock()", "ContinuousClock()"),
        ("_Concurrency.Task.sleep(for: .seconds(1))", "Task.sleep"),
        ("Foundation.Date.init()", "Date()"),
    ])
    func qualifiedClockContradicts(expression: String, marker: String) throws {
        let source = "func f() async throws { _ = try await \(expression) }"
        let function = try #require(Parser.parse(source: source).statements.first?.item.as(FunctionDeclSyntax.self))
        #expect(ClockDeterminismRefuter().refutation(for: function)?.marker == marker)
    }

    // MARK: - What only shares a name

    @Test("a type or function of another module, or a nested one, is not a source", arguments: [
        "Other.Locale.current",
        "Other.Date()",
        "Other.Date.now",
        "Other.ContinuousClock()",
        "Other.ContinuousClock.init()",
        "Other.DispatchTime.now()",
        "Other.Task.sleep(for: .seconds(1))",
        "Task.sleep(for: .seconds(1), clock: Other.ContinuousClock.continuous)",
        "Other.UUID()",
        "Kit.Foundation.Locale.current",
        "Kit.Swift.ContinuousClock()",
        "host.mach_absolute_time()",
        "random.arc4random()",
        "host.Foundation.arc4random()",
        // Each name is accepted only behind a module it can be reached through.
        "Dispatch.Locale.current",
        "Swift.Date()",
        "Foundation.ContinuousClock()",
        "Darwin.UUID()",
    ])
    func sourceNamesakes(expression: String) {
        #expect(firstSource(in: "let value = " + expression) == nil, "\(expression)")
    }

    @Test("what was handed in, or reads nothing, is still not a source when qualified", arguments: [
        "clock.now",
        "self.clock.now",
        "config.current",
        "environment.locale.current",
        "_Concurrency.Task.sleep(for: .seconds(1), tolerance: nil, clock: clock)",
        "Swift.Int.random(in: 0..<10, using: &generator)",
        "Foundation.Date(timeIntervalSince1970: 0)",
        "Date.init(timeIntervalSince1970: 0)",
        "Foundation.UUID(uuidString: text)",
        "UUID.init(uuidString: text)",
        "Foundation.Locale(identifier: name)",
        "Swift.ContinuousClock.self",
        // A static method named `init`, not the initializer.
        "ContinuousClock.`init`()",
    ])
    func qualifiedInjectedOrFixed(expression: String) {
        #expect(firstSource(in: "let value = " + expression) == nil, "\(expression)")
    }

    // MARK: - The purity oracle

    @Test("a function that reads a qualified source is refuted by the classifier", arguments: [
        ("func f() -> Int { run(Swift.ContinuousClock()) }", "ContinuousClock()"),
        ("func f() -> Int { run(ContinuousClock.init()) }", "ContinuousClock()"),
        ("func f() -> String { Foundation.Locale.current.identifier }", "Locale.current"),
        ("func f() -> UInt64 { Dispatch.DispatchTime.now().uptimeNanoseconds }", "DispatchTime.now"),
        ("func f() -> UInt64 { Darwin.mach_absolute_time() }", "mach_absolute_time()"),
        ("func f() { Task { try await _Concurrency.Task.sleep(for: .seconds(1)) } }", "Task.sleep"),
    ])
    func qualifiedSourceRefutes(source: String, marker: String) throws {
        guard case .nondeterminismSource(let found)? = try refutation(source) else {
            Issue.record("not refuted by the classifier: \(source)")
            return
        }
        #expect(found.marker == marker)
    }

    /// The reads the classifier leaves to the oracle's own position predicates.
    @Test("a setting or construction only the oracle knows is refuted when qualified", arguments: [
        ("func f(_ d: Day) -> Int { Foundation.Calendar.current.component(.year, from: d) }", "Calendar.current"),
        ("func f(_ d: Day) -> Int { Calendar.self.current.component(.year, from: d) }", "Calendar.current"),
        ("func f() -> String { Foundation.NSLocale.current.identifier }", "NSLocale.current"),
        ("func f() -> String { Foundation.NSUUID().uuidString }", "NSUUID()"),
        ("func f() -> String { Foundation.NSUUID.init().uuidString }", "NSUUID()"),
        ("func f() -> String { NSUUID.self.init().uuidString }", "NSUUID()"),
        ("func f() -> String { `Foundation`.`NSUUID`().uuidString }", "NSUUID()"),
        ("func f() -> Double { Foundation.DateInterval().duration }", "DateInterval()"),
        ("func f(_ d: NSDate) -> Bool { d.isEqual(to: Foundation.NSDate.now) }", "NSDate.now"),
        ("func f() -> UInt32 { Foundation.arc4random() }", "arc4random"),
    ])
    func qualifiedMarkerRefutes(source: String, marker: String) throws {
        #expect(try refutation(source) == .nondeterministicMarker(marker), "\(source)")
    }

    /// The default is judged with its parameter's type in front of it, module and all.
    @Test("a default is read through a qualified parameter type", arguments: [
        ("func f(_ n: Int, locale: Foundation.Locale = .current) -> Int { n }", "Locale.current"),
        ("func f(_ n: Int, locale: Swift.ContinuousClock = .init()) -> Int { n }", "ContinuousClock()"),
    ])
    func classifiedDefault(source: String, marker: String) throws {
        guard case .refutingDefaultArgument("locale", .nondeterminismSource(let found))? = try refutation(source) else {
            Issue.record("the default is not refuted by the classifier: \(source)")
            return
        }
        #expect(found.marker == marker)
    }

    @Test("a default that reads the calendar through its qualified type")
    func calendarDefault() throws {
        #expect(try refutation("func f(_ n: Int, in calendar: Foundation.Calendar = .current) -> Int { n }")
            == .refutingDefaultArgument(parameter: "calendar", cause: .nondeterministicMarker("Calendar.current")))
    }

    @Test("a function that names only a namesake, or an injected source, stays pure", arguments: [
        "func f() -> Level { Other.Locale.current.level }",
        "func f() -> Level { Other.Calendar.current.level }",
        "func f() -> Level { Kit.Foundation.Calendar.current.level }",
        "func f() -> Level { Dispatch.Calendar.current.level }",
        "func f() -> Int { Other.NSUUID().count }",
        "func f() -> Int { Kit.Foundation.NSUUID().count }",
        "func f(_ factory: Factory) -> Int { factory.NSUUID().count }",
        "func f() -> Int { Other.NSDate.now.count }",
        "func f(_ text: String) -> Foundation.NSUUID? { Foundation.NSUUID(uuidString: text) }",
        "func f(_ a: Day, _ b: Day) -> Double { Foundation.DateInterval(start: a, end: b).duration }",
        "func f() -> Any.Type { Foundation.NSUUID.self }",
        "func f(_ clock: ContinuousClock) -> ContinuousClock.Instant { clock.now }",
        "func f(_ config: Configuration) -> Int { config.current.level }",
        "func f(_ locale: Foundation.Locale) -> String { locale.identifier }",
        "func f() -> Other.Clock { Other.ContinuousClock() }",
    ])
    func sourceNamesakesStayPure(source: String) throws {
        #expect(try refutation(source) == nil, "\(source)")
    }
}
