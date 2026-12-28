import SwiftEffectInference
import Testing

/// Calls of something that is declared inside a function.
@Suite("EffectSymbolTable — names inside functions")
struct LocalCalleeTests {

    private static let safeJob = "func run(job: () -> Void) { ok() }"

    @Test("A function inside the caller is the one it calls", arguments: [
        ("func run(job: () -> Void)", "func run(_ body: () -> Void)", "run { }"),
        ("func run(job: () -> Void)", "func run(action: () -> Void)", "run { }"),
        ("func pay(amount: Int, later: Bool = false)", "func pay(amount: Int, now: Bool = true)", "pay(amount: 1)"),
        ("func pay(amount: Int, later: Bool = false)", "func pay(amount: Int)", "pay(amount: 1)"),
        ("func pay(amount: Int)", "func pay(amount: Int, now: Bool = true)", "pay(amount: 1)"),
    ])
    func localFunction(outer: String, inner: String, call: String) {
        for safe in [Caller.safe + outer + " {}", outer + " { ok() }"] {
            let unsafe = "\(inner) { charge() }; \(call)"
            #expect(Caller.effect(ofCalling: unsafe, [safe], multiHop: false) != .idempotent)
            #expect(Caller.effect(ofCalling: unsafe, [safe], multiHop: true) == .nonIdempotent)
            #expect(Caller.effect(ofCalling: "\(inner) { mystery() }; \(call)", [safe], multiHop: true) == nil)
        }
        // In another function it doesn't matter.
        let elsewhere = "func other() { \(inner) { mystery() } }"
        #expect(Caller.effect(ofCalling: call, [Caller.safe + outer + " {}", elsewhere], multiHop: true) == .idempotent)
    }

    @Test("A value inside the caller hides a function with its name", arguments: [
        "let run = makeRunner(); run { }", "use { (run: (() -> Void) -> Void) in run { } }", "let run = one; run({ })",
        "if let run { run { } }",
    ])
    func localValue(calls: String) {
        for label in ["action", "_"] {
            let global = Caller.safe + "func run(\(label) body: () -> Void) {}"
            for multiHop in [false, true] {
                #expect(Caller.effect(ofCalling: calls, [global], multiHop: multiHop) == nil)
            }
        }
    }

    @Test("What is declared inside another function isn't what is called", arguments: [
        "let run = make(); run { }", "use { (run: () -> Void) in run() }", "run { }", "run()", "store.run { }",
    ])
    func otherFunction(calls: String) {
        for annotation in ["", Caller.safe] {
            let other = "func other() {\n\(annotation)func run(count: Int = 0, action: () -> Void = {}) { ok() }\n}"
            #expect(Caller.effect(ofCalling: calls, [other], multiHop: true) == nil)
        }
    }

    @Test("A function's own is taken, whatever another has inside")
    func ownFunction() {
        for body in ["charge()", "mystery()"] {
            let other = "func other() { func run(action: () -> Void) { \(body) } }"
            let own = "func run(_ job: () -> Void) { ok() }; run { }"
            #expect(Caller.effect(ofCalling: own, [other], multiHop: true) == .idempotent)
        }
    }

    @Test("A member of a type inside a function counts like any other", arguments: [
        ("struct Spy { func run(_ job: () -> Void) { charge() } }; Spy().run { }", safeJob),
        ("struct Spy { func run(_ job: () -> Void) { charge() }; func test() { run { } } }; Spy().test()", safeJob),
        ("struct Spy { func pay(_ n: Int) { charge() } }; Spy().pay(1)",
         "func pay(_ n: Int, later: Bool = false) { ok() }"),
    ])
    func localType(calls: String, global: String) {
        #expect(Caller.effect(ofCalling: calls, [global], multiHop: true) == .nonIdempotent)
        let unknown = calls.replacing("charge()", with: "mystery()")
        #expect(Caller.effect(ofCalling: unknown, [global], multiHop: true) == nil)
    }

    @Test("A declaration that is perhaps the one counts together with those elsewhere", arguments: [
        "#if DEBUG\nfunc run(_ job: () -> Void) { | }\n#endif\nrun { }",
        "#if DEBUG\nlet mode = 1\n#else\nfunc run(_ job: () -> Void) { | }\n#endif\nrun { }",
        "func run(_ job: () -> Void) { | }; struct Spy { func test() { run { } } }; Spy().test()",
    ])
    func perhaps(calls: String) {
        for global in [Self.safeJob, Caller.safe + "func run(job: () -> Void) {}"] {
            let unsafe = calls.replacing("|", with: "charge()"), unknown = calls.replacing("|", with: "mystery()")
            #expect(Caller.effect(ofCalling: unsafe, [global], multiHop: true) == .nonIdempotent)
            #expect(Caller.effect(ofCalling: unknown, [global], multiHop: true) == nil)
            let safe = calls.replacing("|", with: "ok()")
            #expect(Caller.effect(ofCalling: safe, [global], multiHop: true) == .idempotent)
        }
    }

    @Test("Functions elsewhere count only if it isn't certain that a local one is meant")
    func elsewhere() {
        let global = "func run(job: () -> Void) { charge() }"
        for (calls, effect) in [
            ("func run(_ job: () -> Void) { ok() }; run { }", Effect.idempotent),
            ("#if DEBUG\nfunc run(_ job: () -> Void) { ok() }\n#endif\nrun { }", .nonIdempotent),
        ] {
            #expect(Caller.effect(ofCalling: calls, [global], multiHop: true) == effect)
        }
        // The type can have a function with the name, which hides the one outside.
        let member = "struct Spy { func run(_ work: () -> Void) { charge() }; func test() { run { } } }; Spy().test()"
        let calls = "func run(job: () -> Void) { ok() }; \(member)"
        #expect(Caller.effect(ofCalling: calls, [], multiHop: true) == .nonIdempotent)
    }

    @Test("Of two that are perhaps the one, something has to be known about both", arguments: [
        "#if DEBUG\nfunc run(_ job: () -> Void) { ok() }\n#else\nlet run = make()\n#endif\nrun { }",
        "func run(_ job: () -> Void) { ok() }; use {\n#if DEBUG\nfunc run(job: () -> Void) {}\n#endif\nrun { } }",
    ])
    func twoLocal(calls: String) {
        #expect(Caller.effect(ofCalling: calls, [], multiHop: true) == nil)
    }

    @Test("So does a value that is perhaps the one", arguments: [
        "#if DEBUG\nlet run = make()\n#endif\nrun { }", "let run = make(), result: Void = run { }",
        "switch mode {\ncase .one:\n#if DEBUG\nlet run = make()\n#endif\nrun { }\ndefault: break\n}",
        "let run = make(); struct Spy { func test() { run { } } }; Spy().test()",
    ])
    func perhapsValue(calls: String) {
        for global in [Self.safeJob, Caller.safe + "func run(job: () -> Void) {}"] {
            #expect(Caller.effect(ofCalling: calls, [global], multiHop: true) == nil)
        }
    }

    @Test("A name that isn't seen yet hides nothing", arguments: [
        "run { }; let run = 1", "let run = run { }", "let job = { run { } }; job()", "self.run { }; let run = 1",
        "if let run = run({ }) { ok() }", "{ let run = 1 }(); run { }",
    ])
    func notHidden(calls: String) {
        let global = Caller.unsafe + "func run(_ job: () -> Void) {}"
        #expect(Caller.effect(ofCalling: calls, [global], multiHop: false) == .nonIdempotent)
    }

    @Test("Nothing is known about a function inside a closure, which isn't in the table")
    func inClosure() {
        let calls = "use { func run(_ job: () -> Void) { charge() }; run { } }"
        #expect(Caller.effect(ofCalling: calls, [Self.safeJob], multiHop: true) == nil)
    }
}
