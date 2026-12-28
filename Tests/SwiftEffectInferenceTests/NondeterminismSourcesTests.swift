@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// The classifier is consumed by two questions with different tolerances — a
/// lint rule that must not cry wolf, and a clock refuter that must not
/// contradict an honest annotation — so these pin both what it finds and what it
/// deliberately lets through.
@Suite("Nondeterminism sources: classification")
struct NondeterminismSourcesTests {

    /// Classifies every expression in a snippet and returns the first source, so
    /// a test can write the expression as it appears in real code rather than
    /// hand-building syntax nodes.
    private func firstSource(in source: String) -> NondeterminismSource? {
        final class Collector: SyntaxVisitor {
            var found: NondeterminismSource?

            override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
                if found == nil { found = NondeterminismSources.source(of: node) }
                return .visitChildren
            }
            override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
                if found == nil { found = NondeterminismSources.source(of: node) }
                return .visitChildren
            }
        }
        let collector = Collector(viewMode: .sourceAccurate)
        collector.walk(Parser.parse(source: source))
        return collector.found
    }

    /// The clock kinds are split rather than lumped, because two consumers draw
    /// their lines in different places: the clock-determinism refuter wants all
    /// of them, and SwiftProjectLint's nondeterminism rule reports only
    /// `wallClockNow`. A single `.clock` case would force one of them to filter
    /// on spelling.
    @Test("time sources carry the kind their consumer filters on", arguments: [
        ("let stamp = Date()", NondeterminismSource.Kind.wallClockNow, "Date()"),
        ("let stamp = Date.now", .wallClockNow, "Date.now"),
        ("let elapsed = CFAbsoluteTimeGetCurrent()", .wallClockNow, "CFAbsoluteTimeGetCurrent()"),
        ("let stamp = Date(timeIntervalSinceNow: 60)", .wallClockOffset, "Date(timeIntervalSinceNow:)"),
        ("let clock = ContinuousClock()", .clockAcquisition, "ContinuousClock()"),
        ("let clock = SuspendingClock()", .clockAcquisition, "SuspendingClock()"),
        ("let instant = ContinuousClock.now", .clockAcquisition, "ContinuousClock.now"),
        ("let ticks = mach_absolute_time()", .monotonicClock, "mach_absolute_time()"),
        ("let stamp = DispatchTime.now()", .monotonicClock, "DispatchTime.now"),
        ("try await Task.sleep(for: .seconds(1))", .timedSuspension, "Task.sleep"),
        // The system's own clocks, though each is passed as an argument.
        ("try await Task.sleep(for: .seconds(1), clock: .continuous)", .timedSuspension, "Task.sleep"),
        ("try await Task.sleep(for: .seconds(1), tolerance: nil, clock: .suspending)", .timedSuspension, "Task.sleep"),
        ("try await Task.sleep(until: deadline, clock: .continuous)", .timedSuspension, "Task.sleep"),
        ("try await Task.sleep(until: deadline, clock: ContinuousClock.continuous)", .timedSuspension, "Task.sleep"),
        // A clock made for the sleep is a source by itself, and only that one is given.
        ("try await Task.sleep(for: .seconds(1), clock: ContinuousClock())", .clockAcquisition, "ContinuousClock()"),
    ])
    func timeSources(source: String, kind: NondeterminismSource.Kind, marker: String) {
        let found = firstSource(in: source)
        #expect(found?.kind == kind)
        #expect(found?.marker == marker)
    }

    /// `Date(timeIntervalSinceNow:)` reports under its own spelling rather than
    /// folded into `Date()`. A diagnostic naming the initializer the author
    /// actually wrote is the difference between "this reads the clock" and
    /// "which of these reads the clock".
    @Test("the offset initializer is named faithfully, not normalised")
    func offsetInitializerKeepsItsSpelling() {
        #expect(firstSource(in: "let soon = Date(timeIntervalSinceNow: 60)")?.marker
            == "Date(timeIntervalSinceNow:)")
    }

    @Test("randomness sources are classified as randomness", arguments: [
        ("let value = arc4random()", "arc4random()"),
        ("let value = drand48()", "drand48()"),
        ("let value = Int.random(in: 0..<10)", ".random(…)"),
        ("let value = values.randomElement()", ".randomElement(…)"),
        ("let value = values.shuffled()", ".shuffled(…)"),
    ])
    func randomnessSources(source: String, marker: String) {
        let found = firstSource(in: source)
        #expect(found?.kind == .randomness)
        #expect(found?.marker == marker)
    }

    @Test("a fresh UUID is identity, not clock or randomness")
    func identitySource() {
        let found = firstSource(in: "let identifier = UUID()")
        #expect(found?.kind == .identity)
        #expect(found?.marker == "UUID()")
    }

    @Test("ambient environment reads are their own kind", arguments: [
        ("let locale = Locale.current", "Locale.current"),
        ("let zone = TimeZone.current", "TimeZone.current"),
    ])
    func ambientEnvironmentSources(source: String, marker: String) {
        let found = firstSource(in: source)
        #expect(found?.kind == .ambientEnvironment)
        #expect(found?.marker == marker)
    }

    /// The injection seams. Each of these is the reproducible spelling of a
    /// source above, and the classifier has to tell them apart by the argument's
    /// label, and for a `clock:` also by whether the clock is the system's. A bare
    /// token scan cannot do this, which is the reason this type exists next to
    /// `PurityInferrer` rather than inside it.
    @Test("a supplied source of unpredictability is not a source", arguments: [
        "let value = Int.random(in: 0..<10, using: &generator)",
        "let value = values.shuffled(using: &generator)",
        "let value = values.randomElement(using: &generator)",
        "try await Task.sleep(for: .seconds(1), tolerance: nil, clock: clock)",
        "try await Task.sleep(for: .seconds(1), clock: self.clock)",
        // Someone's own clock, whatever it is called.
        "try await Task.sleep(for: .seconds(1), clock: clocks.continuous)",
        "try await Task.sleep(for: .seconds(1), clock: TestClock.suspending)",
        "try await Task.sleep(for: .seconds(1), clock: .immediate)",
        // The label counts, not the name: this duration is the package's own.
        "try await Task.sleep(for: .continuous, clock: clock)",
    ])
    func injectedForms_areNotSources(source: String) {
        #expect(firstSource(in: source) == nil)
    }

    @Test("a Date built from a fixed reference point is deterministic", arguments: [
        "let epoch = Date(timeIntervalSince1970: 0)",
        "let epoch = Date(timeIntervalSinceReferenceDate: 0)",
        "let later = Date(timeInterval: 60, since: epoch)",
    ])
    func fixedDates_areNotSources(source: String) {
        #expect(firstSource(in: source) == nil)
    }

    @Test("a UUID parsed from a string is determined by its input")
    func parsedUUID_isNotASource() {
        #expect(firstSource(in: #"let identifier = UUID(uuidString: "…")"#) == nil)
    }

    @Test("reading `now` on an injected clock is reproducible")
    func injectedClockRead_isNotASource() {
        #expect(firstSource(in: "let instant = clock.now") == nil)
    }

    @Test("a time type named in a signature is not an expression")
    func typeAnnotation_isNotASource() {
        #expect(firstSource(in: "func format(stamp: Date, clock: ContinuousClock) -> String { \"\" }") == nil)
    }

    @Test("`current` on a type this classifier does not know is not ambient")
    func unknownCurrent_isNotASource() {
        #expect(firstSource(in: "let step = workflow.current") == nil)
    }

    /// A consumer converts the position to the line and column it reports, so it is where the
    /// expression starts: past its leading trivia, and at the bottom of a chain rather than at the
    /// member that made it a source. One expression per way the classifier can report.
    @Test("a source is located where its expression starts", arguments: [
        "Date()",
        "Date(timeIntervalSinceNow: 60)",
        "UUID()",
        "ContinuousClock()",
        "CFAbsoluteTimeGetCurrent()",
        "mach_absolute_time()",
        "arc4random()",
        "Task.sleep(for: .seconds(1))",
        "DispatchTime.now()",
        "values.map { $0 }.shuffled()",
        "Date.now",
        "Locale.current",
    ])
    func position(expression: String) {
        let prefix = "let first = 0\nlet value =\n    /* leading trivia */ "
        let found = firstSource(in: prefix + expression)
        #expect(found?.position == AbsolutePosition(utf8Offset: prefix.utf8.count))
    }
}
