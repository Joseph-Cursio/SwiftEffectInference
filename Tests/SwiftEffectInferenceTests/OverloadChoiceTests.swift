import SwiftEffectInference
import Testing

/// Two functions with one name, and which of them a call with a trailing closure reaches.
@Suite("EffectSymbolTable — a choice between two functions")
struct OverloadChoiceTests {

    /// Two functions that a call could reach, and the one that Swift takes.
    struct Choice: Sendable, CustomTestStringConvertible {
        let taken: String
        let other: String
        var call = "run { }"

        var testDescription: String { "\(taken) before \(other)" }

        /// The effect of the call. In each argument, `|` stands for the function's own source.
        func effect(_ takenSource: String, _ otherSource: String, multiHop: Bool) -> Effect? {
            let functions = [Self.fill(takenSource, with: taken), Self.fill(otherSource, with: other)]
            let effects = [functions, functions.reversed()].map {
                Caller.effect(ofCalling: call, $0, multiHop: multiHop)
            }
            #expect(effects[0] == effects[1], "The order makes a difference")
            return effects[0]
        }

        /// Types come before the function, each followed by `;`, and the type that it is in before a `{`.
        private static func fill(_ source: String, with function: String) -> String {
            var types = function.split(separator: "; ").map(String.init)
            var last = types.removeLast()
            var end = ""
            if last.hasPrefix("extension") {
                types.append("extension Card {")
                last = String(last.dropFirst("extension Card { ".count))
                end = "\n}"
            }
            return (types + [source.replacing("|", with: last)]).joined(separator: "\n") + end
        }
    }

    /// Swift can only take the first: no closure can go to the other.
    static let certain = [
        Choice(taken: Caller.defaulted, other: "func run(_ count: Int)"),
        Choice(taken: Caller.defaulted, other: "func run(_ counts: [Int])"),
        Choice(taken: Caller.defaulted, other: "func run(_ value: @autoclosure () -> Bool)"),
        Choice(taken: Caller.defaulted, other: "enum Stage {}; func run(for stage: Stage)"),
        Choice(taken: Caller.defaulted, other: "typealias ID = Int; func run(_ id: ID?)"),
        Choice(taken: "typealias ID = Int; func run(action: () -> Void)", other: "func run(_ id: ID?)"),
        Choice(taken: "protocol P {}; func run(action: () -> Void)", other: "func run(_ value: some P)"),
    ]

    /// swiftc 6.4 takes the first, for reasons that the syntax doesn't always show.
    static let uncertain = [
        Choice(taken: Caller.exact, other: Caller.defaulted),
        Choice(taken: "func run(_ body: () -> Void)", other: Caller.defaulted),
        Choice(taken: Caller.defaulted, other: "mutating func run(action: () -> Void)", call: "card.run { }"),
        Choice(taken: Caller.defaulted, other: "@available(macOS 99, *) func run(action: () -> Void)"),
        Choice(taken: Caller.defaulted, other: "private func run(action: () -> Void)"),
        Choice(taken: Caller.defaulted, other: "func run(@Builder action: () -> Void)"),
        Choice(
            taken: "func run(make: () -> Int = { 1 }, then: () -> Void = {})",
            other: "func run(make: () -> Int)"
        ),
        Choice(
            taken: "enum Store { typealias Set = () -> Void }; func run(with set: Store.Set)",
            other: Caller.defaulted
        ),
        Choice(
            taken: "enum Fetch { typealias Result = () -> Void }; func run(_ result: Fetch.Result)",
            other: Caller.defaulted
        ),
        Choice(
            taken: "func retry(count: Int, action: () -> Void)",
            other: "func retry(count: Int, wait: Int = 0, action: () -> Void)",
            call: "retry(count: 1) { }"
        ),
        Choice(taken: "func run(action: () -> Void)", other: "func run(done: (() -> Void)?)"),
        Choice(taken: "func run(action: () throws -> Void) rethrows", other: Caller.defaulted),
        Choice(taken: Caller.defaulted, other: "func run<Value>(_ value: Value)"),
        Choice(taken: Caller.defaulted, other: "func run(_ value: Any)"),
        Choice(taken: Caller.defaulted, other: "func run(done: (() -> Void)?)"),
        Choice(taken: Caller.defaulted, other: "func run(action: () async -> Void)"),
        Choice(taken: Caller.defaulted, other: "func run(action: @MainActor () -> Void)"),
        Choice(taken: Caller.defaulted, other: "func run(action: () -> Void) async"),
        Choice(
            taken: "func run(later: Bool = false, action: (Int) -> Void)",
            other: Caller.exact,
            call: "run { _ in }"
        ),
        // Names for function types, in every form.
        Choice(taken: "typealias Job = () -> Void; func run(job: Job)", other: Caller.defaulted),
        Choice(taken: "typealias Job = () -> Void; func run(job: Job?)", other: Caller.defaulted),
        Choice(taken: "typealias Job = () -> Void; typealias Work = Job; func run(job: Work)", other: Caller.defaulted),
        Choice(taken: "typealias Job = (() -> Void)?; func run(job: Job)", other: Caller.defaulted),
        Choice(taken: "typealias Job<T> = () -> T; func run(job: Job<Void>)", other: Caller.defaulted),
        Choice(
            taken: "func run(job: Optional<() -> Void>)",
            other: "func run(later: Bool = false, _ job: (() -> Void)?)"
        ),
        // The types that functions are in aren't looked at.
        Choice(taken: "extension Card { \(Caller.defaulted)", other: Caller.exact, call: "Card().run { }"),
        Choice(taken: "extension Card { \(Caller.exact)", other: "func run(body: () -> Void)", call: "Card().run { }"),
    ]

    @Test("Of two declared functions, the effect is that of the one Swift takes", arguments: certain)
    func bothDeclared(choice: Choice) {
        for (taken, other, effect) in [
            (Caller.safe, Caller.unsafe, Effect.idempotent), (Caller.unsafe, Caller.safe, .nonIdempotent),
        ] {
            #expect(choice.effect("\(taken)| {}", "\(other)| {}", multiHop: false) == effect)
        }
    }

    @Test("If it isn't certain which one that is, they have to agree", arguments: uncertain)
    func uncertainDeclared(choice: Choice) {
        #expect(choice.effect("\(Caller.safe)| {}", "\(Caller.unsafe)| {}", multiHop: false) == nil)
        #expect(choice.effect("\(Caller.unsafe)| {}", "\(Caller.safe)| {}", multiHop: false) == nil)
        #expect(choice.effect("\(Caller.safe)| {}", "\(Caller.safe)| {}", multiHop: false) == .idempotent)
    }

    @Test("One that declares nothing isn't passed over when Swift takes it", arguments: certain + uncertain)
    func takenIsUndeclared(choice: Choice) {
        #expect(choice.effect("| { charge() }", "\(Caller.safe)| {}", multiHop: false) == nil)
        #expect(choice.effect("| { charge() }", "\(Caller.safe)| {}", multiHop: true) == .nonIdempotent)
        #expect(choice.effect("| { mystery() }", "\(Caller.safe)| {}", multiHop: true) == nil)
        #expect(choice.effect("| { mystery() }", "| { ok() }", multiHop: true) == nil)
    }

    @Test("One that declares nothing doesn't hide the one Swift takes", arguments: certain + uncertain)
    func otherIsUndeclared(choice: Choice) {
        for multiHop in [false, true] {
            #expect(choice.effect("\(Caller.unsafe)| {}", "| { ok() }", multiHop: multiHop) == .nonIdempotent)
        }
    }
}
