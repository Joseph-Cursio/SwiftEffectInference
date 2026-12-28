import SwiftEffectInference
import Testing

/// Whether a trailing closure can go to a function, by the type of its parameter.
@Suite("EffectSymbolTable — what takes a closure")
struct ClosureFitTests {

    @Test("A type that certainly takes a closure", arguments: [
        "func run(action: (() -> Void)!)", "func run(action: Optional<() -> Void>)", "func run(action: ((() -> Void)))",
        "enum Kind { typealias Job = () -> Void }\nfunc run(action: Kind.Job)",
        "func run(first: Unknown = .none, action: () -> Void = {})",
        "func run(_ job: @autoclosure () -> () -> Void)",
        "let run: ((() -> Void)?) -> Void = { action in charge() }; func unused()",
    ])
    func takesClosure(function: String) {
        #expect(Caller.effect(ofCalling: "run { }", [function + " { charge() }"], multiHop: true) == .nonIdempotent)
    }

    @Test("A name that can mean several things may take one", arguments: [
        "enum Stage {}\nstruct Box<Stage> { func run(_ stage: Stage) { | } }",
        "enum Stage {}\nprotocol Box { associatedtype Stage }\nextension Box { func run(_ stage: Stage) { | } }",
        "typealias Job = Int\nstruct Box { typealias Job = () -> Void; func run(_ job: Job) { | } }",
        "struct Job {}\nstruct Box { typealias Job = () -> Void; func run(_ job: Job) { | } }",
        "struct Upload { enum Handler {} }\nfunc run(with handler: Kit.Handler) { | }",
        "func run<Data>(_ data: Data) { | }", "func run<Value>(_ value: @autoclosure () -> Value) { | }",
        "enum Store { typealias Set = () -> Void }\nfunc run(with set: Store.Set) { | }",
        "typealias Job = Job\nfunc run(_ job: Job) { | }",
    ])
    func ambiguousName(source: String) {
        let call = "box.run { }", safe = Caller.safe + Caller.exact + " {}"
        for (body, effect) in [("charge()", Effect.nonIdempotent), ("mystery()", nil)] {
            let function = source.replacing("|", with: body)
            #expect(Caller.effect(ofCalling: call, [function, safe], multiHop: true) == effect)
        }
        let alone = source.replacing("|", with: "charge()")
        #expect(Caller.effect(ofCalling: call, [alone], multiHop: true) == nil)
    }

    @Test("Next to one that declares an effect, one with the same signature is noise")
    func sameSignature() {
        let card = "struct Card {\n\(Caller.safe)\(Caller.exact) {}\n}"
        let cash = "struct Cash { \(Caller.exact) { mystery() } }"
        #expect(Caller.effect(ofCalling: "Card().run { }", [card, cash], multiHop: true) == .idempotent)
    }

    @Test("If one of several is known to be unsafe, nothing need be known about the rest")
    func unsafeIsEnough() {
        let card = "struct Card { func run(action: () -> Void) { charge() } }"
        let cash = "struct Cash { func run(body: () -> Void) { mystery() } }"
        #expect(Caller.effect(ofCalling: "Card().run { }", [card, cash], multiHop: true) == .nonIdempotent)
    }
}
