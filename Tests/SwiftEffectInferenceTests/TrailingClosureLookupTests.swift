import SwiftEffectInference
import SwiftParser
import Testing

/// Which function a call reaches when it is written with a trailing closure or leaves out a default value.
/// https://github.com/Joseph-Cursio/SwiftEffectInference/issues/44
@Suite("EffectSymbolTable — calls that leave something out")
struct TrailingClosureLookupTests {

    /// The table in issue 44.
    @Test("A declared effect is found through a trailing closure", arguments: [
        ("func perform(action: () -> Void) {}", "perform { }"),
        ("func perform(action: () -> Void) {}", "perform(action: { })"),
        ("func retry(count: Int, operation: () -> Void) {}", "retry(count: 3) { }"),
        ("func load(onSuccess: () -> Void, onFailure: () -> Void) {}", "load { } onFailure: { }"),
        ("func run(_ body: () -> Void) {}", "run { }"),
        ("func show(animated: Bool = true, completion: (() -> Void)? = nil) {}", "show { }"),
        ("var perform: (_ action: () -> Void) -> Void", "perform { }"),
    ])
    func declared(function: String, call: String) {
        for multiHop in [false, true] {
            let found = Caller.inference(ofCalling: call, [Caller.unsafe + function], multiHop: multiHop)
            #expect(found == BodyInference(effect: .nonIdempotent, depth: 1, anchor: .declared))
        }
    }

    @Test("An effect from a body is found by a call that leaves something out", arguments: [
        ("func wrapper(action: () -> Void) { charge() }", "wrapper { }"),
        ("func retry(count: Int, operation: () -> Void) { charge() }", "retry(count: 3) { }"),
        ("func pay(amount: Int, later: Bool = false) { charge() }", "pay(amount: 1)"),
        ("let wrapper = { (action: () -> Void) in charge() }", "wrapper { }"),
    ])
    func inferred(function: String, call: String) {
        #expect(Caller.effect(ofCalling: call, [function], multiHop: false) == nil)
        let found = Caller.inference(ofCalling: call, [function], multiHop: true)
        #expect(found == BodyInference(effect: .nonIdempotent, depth: 2, anchor: .declared))
    }

    @Test("Of several that only bodies say something about, the most unsafe counts, once all are known")
    func severalInferred() {
        let card = "struct Card { func run(first: Int = 0, action: () -> Void) { ok() } }"
        let cash = "struct Cash { func run(last: Int = 0, action: () -> Void) { charge() } }"
        let coin = "struct Coin { func run(next: Int = 0, action: () -> Void) { mystery() } }"
        #expect(Caller.effect(ofCalling: "run { }", [card, cash], multiHop: true) == .nonIdempotent)
        #expect(Caller.effect(ofCalling: "run { }", [card], multiHop: true) == .idempotent)
        #expect(Caller.effect(ofCalling: "run { }", [card, coin], multiHop: true) == nil)
    }

    @Test("A function that may not take a closure is never all there is to go by", arguments: [
        "func run(_ value: Any)", "func run<Value>(_ value: Value)", "func run(_ handler: SomeHandler)",
    ])
    func unknownType(function: String) {
        let unsafe = function + " { charge() }"
        #expect(Caller.effect(ofCalling: "run { }", [unsafe], multiHop: true) == nil)
        let safe = Caller.safe + Caller.exact + " {}"
        #expect(Caller.effect(ofCalling: "run { }", [unsafe, safe], multiHop: true) == .nonIdempotent)
        #expect(Caller.effect(ofCalling: "run { }", [function + " { mystery() }", safe], multiHop: true) == nil)
    }

    @Test("Nor is one that its author declares safe", arguments: [
        "func run(request: URLRequest) {}", "func run(_ value: Any) {}", "func run<Value>(value: Value) {}",
        "func run(user: User, note: String = \"\") {}",
    ])
    func unknownTypeDeclared(function: String) {
        for multiHop in [false, true] {
            let call = "context.run { }"
            #expect(Caller.effect(ofCalling: call, [Caller.safe + function], multiHop: multiHop) == nil)
            #expect(Caller.effect(ofCalling: call, [Caller.unsafe + function], multiHop: multiHop) == .nonIdempotent)
            let other = Caller.safe + Caller.exact + " {}"
            #expect(Caller.effect(ofCalling: call, [Caller.safe + function, other], multiHop: multiHop) == .idempotent)
        }
    }

    @Test("Only a closure can be escaping, whatever its type is called", arguments: [
        "@escaping SomeHandler", "@escaping Kit.Handler", "@escaping @Sendable SomeHandler",
    ])
    func escaping(type: String) {
        let function = "func run(_ handler: \(type))"
        #expect(Caller.effect(ofCalling: "run { }", [function + " { charge() }"], multiHop: true) == .nonIdempotent)
        #expect(Caller.effect(ofCalling: "run { }", [Caller.safe + function + " {}"], multiHop: false) == .idempotent)
        for autoclosure in ["() -> Int", "SomeValue"] {
            let value = "func run(_ value: @autoclosure @escaping \(autoclosure)) { charge() }"
            #expect(Caller.effect(ofCalling: "run { }", [value], multiHop: true) == nil)
        }
    }

    @Test("A type that can't be a closure is never taken for one", arguments: [
        "func run(_ count: Int)", "func run(_ counts: [Int: Int])", "func run(_ pair: (Int, Int))",
        "enum Stage {}\nfunc run(for stage: Stage)", "protocol Stage {}\nfunc run(for stage: some Stage)",
        "func run(_ stage: Stage.Type)", "enum Card { enum Stage {} }\nfunc run(for stage: Card.Stage)",
        "extension Query { enum Stage {} }\nextension Query { func other() {} }\nfunc run(for stage: Stage)",
        "enum Stage {}\nfunc run(for stage: Self.Stage)", "typealias Count = Int\nfunc run(_ count: Count)",
        "let run: (Int) -> Void = { count in mystery() }; func unused()",
    ])
    func neverClosure(function: String) {
        let call = "items.run { }"
        #expect(Caller.effect(ofCalling: call, [function + " { charge() }"], multiHop: true) == nil)
        let safe = Caller.safe + Caller.exact + " {}"
        #expect(Caller.effect(ofCalling: call, [function + " { mystery() }", safe], multiHop: true) == .idempotent)
    }

    @Test("A closure property and a disfavored function count too", arguments: [
        "struct Card { let run = { (action: () -> Void) in | } }",
        "struct Card { let run: (() -> Void) -> Void = { action in | } }",
        "struct Card { @_disfavoredOverload func run(action: () -> Void) { | } }",
    ])
    func others(source: String) {
        let card = source.replacing("|", with: "charge()"), coin = source.replacing("|", with: "mystery()")
        for other in ["func run(body: () -> Void) { ok() }", Caller.safe + Caller.defaulted + " {}"] {
            #expect(Caller.effect(ofCalling: "Card().run { }", [card, other], multiHop: false) == nil)
            #expect(Caller.effect(ofCalling: "Card().run { }", [card, other], multiHop: true) == .nonIdempotent)
            #expect(Caller.effect(ofCalling: "Card().run { }", [coin, other], multiHop: true) == nil)
        }
    }

    @Test("An unavailable function doesn't count")
    func unavailable() {
        let old = "@available(*, unavailable) func run(_ body: () -> Void) { mystery() }"
        let new = Caller.safe + Caller.defaulted + " {}"
        #expect(Caller.effect(ofCalling: "run { }", [old, new], multiHop: false) == .idempotent)
    }

    @Test("Only declarations that the call could reach can disagree about it", arguments: [
        ("func pay(amount: Int, later: Bool = false)", "func pay(amount: Int, later: Bool)", "Card().pay(amount: 1)"),
        ("func pay(later: Bool = false, _ then: () -> Void)", "func pay(later: Bool, _ then: () -> Void)", "pay { }"),
        ("func pay(action: () -> Void)", "func pay(action: Int)", "pay { }"),
    ])
    func unrelatedDisagreement(taken: String, other: String, call: String) {
        let functions = ["struct Card {\n\(Caller.unsafe)\(taken) {}\n}", "struct Cash {\n\(Caller.safe)\(other) {}\n}"]
        #expect(Caller.effect(ofCalling: call, functions, multiHop: false) == .nonIdempotent)
    }

    /// The guess isn't asked for either: the authors were, and disagree.
    @Test("Declarations that disagree give no effect", arguments: ["run { }", "run(action: { })"])
    func withdrawn(call: String) {
        let source = Parser.parse(source: """
            struct Card {
                /// @lint.effect idempotent
                func run(action: () -> Void) {}
            }
            struct Cash {
                /// @lint.effect non_idempotent
                func run(action: () -> Void) {}
            }
            func go() { \(call) }
            """)
        var table = EffectSymbolTable.build(from: source)
        table.applyBodyInference(to: [source], multiHop: true) { _ in .idempotent }
        #expect(table.upwardInferredEffect(for: FunctionSignature(name: "go", argumentLabels: [])) == nil)
    }

    @Test("What the closure does still counts", arguments: [true, false])
    func closureCounts(multiHop: Bool) {
        let function = "/// @lint.effect pure\nfunc run(action: () -> Void) {}"
        #expect(Caller.effect(ofCalling: "run { charge() }", [function], multiHop: multiHop) == .nonIdempotent)
        #expect(Caller.effect(ofCalling: "run { mystery() }", [function], multiHop: multiHop) == nil)
    }

    @Test("The other lookups agree")
    func otherLookups() {
        let call = CallSiteShape(
            signature: FunctionSignature(name: "run", argumentLabels: ["_"]), trailingClosureCount: 1
        )
        func table(_ functions: String...) -> EffectSymbolTable {
            EffectSymbolTable.build(from: Parser.parse(source: functions.joined(separator: "\n")))
        }
        let exact = "func run(action: () -> Void) {}"
        let other = Caller.safe + Caller.defaulted + " {}"

        // Here, one that declares nothing is noise, whatever its signature.
        #expect(table(exact, other).effect(for: call) == .idempotent)
        #expect(table(exact, other).declaration(matching: call)?.parameters.count == 2)
        #expect(table(Caller.unsafe + exact, other).effect(for: call) == nil)
        #expect(table(Caller.unsafe + exact, other).declaration(matching: call) == nil)
        #expect(table(Caller.unsafe + "func run(_ count: Int) {}", other).effect(for: call) == .idempotent)
    }
}
