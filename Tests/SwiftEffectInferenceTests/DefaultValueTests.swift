import SwiftEffectInference
import Testing

/// What a parameter's default value says about a call that leaves the parameter out.
@Suite("EffectSymbolTable — default values")
struct DefaultValueTests {

    /// The function's own effect is that of its body, where its default values aren't.
    @Test("A default value that calls something is part of the call that leaves it out", arguments: [
        ("func pay(amount: Int, key: Int = makeKey()) { ok() }", "pay(amount: 1)", "pay(amount: 1, key: 2)"),
        ("func pay(key: Int = 1 + makeKey(), then: () -> Void) { ok() }", "pay { }", "pay(key: 1) { }"),
        ("func pay(amount: Int, then: () -> Void = { makeKey() }) { ok() }", "pay(amount: 1)", "pay(amount: 1) { }"),
        ("func pay(amount: Int, then: () -> Void = notify) { ok() }", "pay(amount: 1)", "pay(amount: 1) { }"),
        ("func pay(amount: Int, then: (() -> Void)? = Self.notify) { ok() }", "pay(amount: 1)", "pay(amount: 1) { }"),
    ])
    func defaultValue(function: String, short: String, full: String) {
        #expect(Caller.effect(ofCalling: short, [function], multiHop: true) == nil)
        #expect(Caller.effect(ofCalling: full, [function], multiHop: true) == .idempotent)
        let unsafe = function.replacing("ok()", with: "charge()")
        #expect(Caller.effect(ofCalling: short, [unsafe], multiHop: true) == .nonIdempotent)
    }

    @Test("Other default values say nothing about the call", arguments: [
        "Int = 1", "Int = Self.count", "Int = count", "Style = .plain", "(() -> Void)? = nil", "() -> Void = {}",
        "(Int) -> Void = { _ in }", "Int = -1", "Double = 60 * 2.5", "[Int] = [1, 2]", "[Int: Int] = [:]",
        "Any = Card.self", "String = #function", "UInt = #line", "[Style] = [.plain]", "Bool = (true)",
    ])
    func harmlessDefault(parameter: String) {
        let function = "func pay(amount: Int, last: \(parameter)) { ok() }"
        #expect(Caller.effect(ofCalling: "pay(amount: 1)", [function], multiHop: true) == .idempotent)
    }

    /// Swift 5 gives the closure to `second`, and Swift 6 to `first`.
    @Test("If the closure can go to either of two parameters, both default values count")
    func eitherParameter() {
        let function = "func run(first: (() -> Void)? = makeJob(), second: (() -> Void)? = nil) { ok() }"
        #expect(Caller.effect(ofCalling: "run { }", [function], multiHop: true) == nil)
    }

    @Test("A default value that can hold a function isn't harmless either", arguments: [
        "Handler = charge", "() -> Void = debug ? charge : clean", "() -> Void = hook ?? charge",
        "() -> Void = (charge)", "Style = Style.plain",
        "() -> Void = charge as () -> Void", "() -> Void = if debug { charge } else { clean }",
        "[() -> Void] = [charge]", "[Int: () -> Void] = [1: charge]", "(Int, () -> Void) = (1, charge)",
        "Int = Counter[1]", "Int = ++count", "Int = #freshKey", "Int = #freshKey()", "Any = Self.charge",
    ])
    func holdsFunction(parameter: String) {
        let function = "func pay(amount: Int, last: \(parameter)) { ok() }"
        #expect(Caller.effect(ofCalling: "pay(amount: 1)", [function], multiHop: true) == nil)
        let generic = "func pay<Job>(amount: Int, last: Job = charge) { ok() }"
        #expect(Caller.effect(ofCalling: "pay(amount: 1)", [generic], multiHop: true) == nil)
    }
}
