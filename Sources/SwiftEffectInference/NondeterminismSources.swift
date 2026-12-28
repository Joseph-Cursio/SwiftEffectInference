import SwiftSyntax

/// A syntactic source of nondeterminism, found in expression position.
///
/// The *classification* only. Whether a given source is a problem — and what to
/// say about it — is the consumer's question: a lint rule exempts parameter
/// defaults and test files, a purity oracle refutes outright, and a
/// clock-determinism check wants the time-related kinds and no others. This type
/// answers "what is this, and where", and stops.
public struct NondeterminismSource: Sendable, Equatable {

    /// Which kind of unpredictability the source introduces. Consumers filter
    /// on this: they routinely want some kinds and not others, and a consumer
    /// that wants them all can ignore it.
    public enum Kind: Sendable, Equatable {

        /// Reads the current wall-clock instant outright: `Date()`, `Date.now`,
        /// `CFAbsoluteTimeGetCurrent()`.
        case wallClockNow

        /// Derives a wall-clock instant *from* now, so it still reads the clock
        /// but takes an argument doing it: `Date(timeIntervalSinceNow:)`.
        ///
        /// Separate from `wallClockNow` because the distinction is load-bearing
        /// for a consumer that draws its line at arity — a rule reporting
        /// "constructions that take no input can only come from ambient state"
        /// includes the first and not the second, and the two cases let it say
        /// so in the type system rather than by matching on spelling.
        case wallClockOffset

        /// Reads a monotonic clock, which does not track wall time but is still
        /// not a function of the inputs: `DispatchTime.now()`,
        /// `mach_absolute_time()`, `clock_gettime()`.
        case monotonicClock

        /// Obtains a host clock object rather than an instant from one:
        /// `ContinuousClock()`, `SuspendingClock()`, and their static `now`.
        case clockAcquisition

        /// Suspends for a duration measured on a clock nobody supplied:
        /// `Task.sleep(for:)`, `Task.sleep(nanoseconds:)`,
        /// `Task.sleep(for:clock: .continuous)`.
        case timedSuspension

        /// Draws from the system RNG: `arc4random()`, `.random(in:)`,
        /// `.shuffled()`.
        case randomness

        /// Generates a fresh identity: `UUID()`.
        case identity

        /// Reads ambient process or user environment: `Locale.current`,
        /// `TimeZone.current`.
        case ambientEnvironment
    }

    public let kind: Kind

    /// The source's name and shape — `"Date()"`, `"Task.sleep"`, `".shuffled(…)"` —
    /// for a consumer that names it in a diagnostic. Without the module, the
    /// `.init` or the backticks it may be written with, so one source has one
    /// marker: `Foundation.Date.init()` is `"Date()"`.
    public let marker: String

    /// Where the source starts, for a consumer that converts to line/column. A
    /// module written in front is part of it.
    public let position: AbsolutePosition

    public init(kind: Kind, marker: String, position: AbsolutePosition) {
        self.kind = kind
        self.marker = marker
        self.position = position
    }
}

/// Classifies expressions that reach for something the inputs do not determine.
///
/// **This is the one place the marker sets live.** Before it, the same
/// argument-aware scan existed twice: here in the leaf, and in SwiftProjectLint's
/// `NonInjectedNondeterminismVisitor` — two implementations of "does this reach
/// for ambient time" in two repositories, which is the drift this package exists
/// to prevent. `PurityInferrer`'s own doc comment named that visitor as the
/// AST-precise counterpart its token scan approximates; the precise form now
/// lives here and the visitor consumes it.
///
/// The clock refuter alone also asks `UnspelledClockReads`. Its reads are kept out of
/// here so that the lint rules don't report more than they mean to.
///
/// ## Expression-shaped and argument-aware, unlike `PurityInferrer`'s token scan
///
/// `PurityInferrer` matches bare identifier tokens and deliberately over-refutes:
/// it treats `Date(timeIntervalSince1970:)` like `Date()` because the cost of
/// being wrong there is one withheld `.pure`. Consumers of *this* type pay
/// differently — a lint rule that fires on a deterministic initializer, or on a
/// type name in a signature, is a false positive an author has to suppress — so
/// this reads the expression's shape and its argument labels:
///
/// - `Date()` and `Date(timeIntervalSinceNow:)` are sources; every other `Date`
///   initializer names a fixed reference point and is not.
/// - `.random(in:using:)` and `Task.sleep(for:tolerance:clock:)` take the source
///   of unpredictability as an argument, so they are reproducible and are not
///   sources. Their un-injected siblings are, and so is a sleep whose `clock:` is
///   `.continuous` or `.suspending`, which are the host's own.
/// - `Date` in a type annotation is not an expression and is never a source.
/// - A name is the same source behind its module, or with `.init` or `.self` written out:
///   `Swift.ContinuousClock()`, `Date.init()`, `Foundation.Locale.current`. Behind any other base it
///   is another type that shares the name, and is not. `LibraryName` says which modules count.
///
/// The two coexist deliberately: `PurityInferrer` answers a whole-domain question
/// where over-refutation is sound, and this answers a located one where it is not.
public enum NondeterminismSources {

    /// Clock types whose construction *is* the acquisition of a host clock. A
    /// clock that arrives as a parameter is constructed in the caller, which is
    /// the injection seam and is not visible here.
    static let ambientClockTypes: Set<String> = [
        "ContinuousClock", "SuspendingClock"
    ]

    /// The static members of `Clock` that give one of the `ambientClockTypes`.
    private static let hostClockMembers: Set<String> = [
        "continuous", "suspending"
    ]

/// Monotonic clock functions with no injected form — no argument makes
    /// `mach_absolute_time()` reproducible — so the bare call is the source.
    static let monotonicClockFunctions: Set<String> = [
        "mach_absolute_time", "mach_continuous_time", "clock_gettime", "gettimeofday"
    ]

    /// The kind of clock a type's static `now` reads, or `nil` when the type is
    /// not one this classifier knows. Keeping the mapping in one place is what
    /// lets the call-position and member-position entry points agree.
    private static func nowKind(ofType typeName: String) -> NondeterminismSource.Kind? {
        switch typeName {
        case "Date": return .wallClockNow
        case "ContinuousClock", "SuspendingClock": return .clockAcquisition
        case "DispatchTime", "DispatchWallTime": return .monotonicClock
        default: return nil
        }
    }

    /// The legacy C RNG entry points.
    static let randomFunctions: Set<String> = [
        "arc4random", "arc4random_uniform", "drand48"
    ]

    /// Stdlib members that draw from the system RNG unless handed one.
    private static let randomMembers: Set<String> = [
        "random", "randomElement", "shuffled"
    ]

    /// Types whose `current` reads ambient process or user environment.
    static let ambientEnvironmentTypes: Set<String> = [
        "Locale", "TimeZone"
    ]

    /// Classifies a call expression, or `nil` when it is not a nondeterminism
    /// source.
    public static func source(of call: FunctionCallExprSyntax) -> NondeterminismSource? {
        // Located only once the call is known to be a source. A call's position
        // is its first token's, and in a member chain `x.a().a()…` that token is
        // at the bottom of the chain: reaching it costs the call's depth, so
        // locating every call up front made classifying a chain quadratic in its
        // length — for the many calls that are not sources at all.
        func found(_ kind: NondeterminismSource.Kind, _ marker: String) -> NondeterminismSource {
            NondeterminismSource(kind: kind, marker: marker, position: call.positionAfterSkippingLeadingTrivia)
        }

        // `Date()`, `UUID()`, `ContinuousClock()`, `arc4random()` — a type or
        // function name callee, its module or `.init` written out or not.
        if let name = LibraryName.called(by: call.calledExpression),
           let source = source(ofCallee: name, in: call, found: found) {
            return source
        }

        // `Task.sleep(…)`, `DispatchTime.now()`, `Int.random(in:)`,
        // `array.shuffled()` — a member callee.
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self) else { return nil }
        let memberName = member.declName.baseName.unquotedName

        if memberName == "sleep" || memberName == "now", let typeName = member.base.flatMap(LibraryName.named) {
            if typeName == "Task", memberName == "sleep", !sleepsOnSuppliedClock(call) {
                return found(.timedSuspension, "Task.sleep")
            }
            if memberName == "now", let kind = nowKind(ofType: typeName) {
                return found(kind, "\(typeName).now")
            }
        }

        // Randomness reads on any receiver, including a chained one
        // (`values.map(…).shuffled()`), so the receiver is not inspected. A
        // supplied `using:` is the injection seam and disqualifies the match.
        if randomMembers.contains(memberName), !drawsFromSuppliedGenerator(call) {
            return found(.randomness, ".\(memberName)(…)")
        }

        return nil
    }

    /// Classifies a call whose callee is the type or function `name`, or `nil`. `found`
    /// is `source(of:)`'s, so the call is located only once it is known to be a source.
    private static func source(
        ofCallee name: String,
        in call: FunctionCallExprSyntax,
        found: (NondeterminismSource.Kind, String) -> NondeterminismSource
    ) -> NondeterminismSource? {
        if name == "Date" {
            if call.arguments.isEmpty {
                return found(.wallClockNow, "Date()")
            }
            if call.arguments.first?.label?.unquotedName == "timeIntervalSinceNow" {
                // Reported under its own spelling, not folded into `Date()`:
                // a diagnostic naming the initializer the author wrote is
                // the difference between "this reads the clock" and "which
                // of these reads the clock".
                return found(.wallClockOffset, "Date(timeIntervalSinceNow:)")
            }
            return nil
        }
        if name == "UUID", call.arguments.isEmpty {
            return found(.identity, "UUID()")
        }
        if ambientClockTypes.contains(name) {
            return found(.clockAcquisition, "\(name)()")
        }
        if name == "CFAbsoluteTimeGetCurrent" {
            return found(.wallClockNow, "\(name)()")
        }
        if monotonicClockFunctions.contains(name) {
            return found(.monotonicClock, "\(name)()")
        }
        if randomFunctions.contains(name) {
            return found(.randomness, "\(name)()")
        }
        return nil
    }

    /// Classifies a member access **not** in call position — `Date.now`,
    /// `Locale.current` — or `nil`.
    ///
    /// The base must be a type name this classifier knows, bare or behind its
    /// module. That is what keeps `clock.now` on an injected parameter out of the
    /// results: `clock` is not a type, and reading an injected clock is
    /// reproducible.
    public static func source(of member: MemberAccessExprSyntax) -> NondeterminismSource? {
        let memberName = member.declName.baseName.unquotedName
        guard memberName == "now" || memberName == "current",
              let typeName = member.base.flatMap(LibraryName.named) else { return nil }
        let kind: NondeterminismSource.Kind? = if memberName == "now" {
            nowKind(ofType: typeName)
        } else {
            ambientEnvironmentTypes.contains(typeName) ? .ambientEnvironment : nil
        }
        return kind.map {
            NondeterminismSource(
                kind: $0,
                marker: "\(typeName).\(memberName)",
                position: member.positionAfterSkippingLeadingTrivia
            )
        }
    }

    /// `Task.sleep(for:tolerance:clock:)` sleeps on the clock it was handed, unless that is one
    /// of the host's own. `Task.sleep(for:)` and `Task.sleep(nanoseconds:)` fall back to the host's.
    static func sleepsOnSuppliedClock(_ call: FunctionCallExprSyntax) -> Bool {
        call.arguments.contains { $0.label?.unquotedName == "clock" && !isHostClockMember($0.expression) }
    }

    /// Whether `expression` is `.continuous` or `.suspending`, with or without its type in front:
    /// `ContinuousClock.continuous`, `Swift.SuspendingClock.suspending`. Behind another base the
    /// name is someone's own clock, as in `clocks.continuous`. `ContinuousClock()` is not asked
    /// about, as the construction is a source by itself.
    private static func isHostClockMember(_ expression: ExprSyntax) -> Bool {
        guard let member = expression.as(MemberAccessExprSyntax.self),
              hostClockMembers.contains(member.declName.baseName.unquotedName) else { return false }
        guard let base = member.base else { return true }
        return LibraryName.named(by: base).map(ambientClockTypes.contains) ?? false
    }

    /// `Int.random(in: r, using: &rng)` is reproducible from a seed — the
    /// testable form — so only the system-RNG spellings are sources.
    static func drawsFromSuppliedGenerator(_ call: FunctionCallExprSyntax) -> Bool {
        call.arguments.contains { $0.label?.unquotedName == "using" }
    }
}
