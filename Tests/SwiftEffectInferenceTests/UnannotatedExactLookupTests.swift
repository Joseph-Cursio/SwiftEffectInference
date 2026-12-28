@testable import SwiftEffectInference
import SwiftParser
import Testing

@Suite("EffectSymbolTable: an unannotated function that a call fits exactly")
struct UnannotatedExactLookupTests {

    private static let declared = """
        /// @lint.effect idempotent
        func save(note: String, force: Bool = false) {}

        """

    private static let call = FunctionSignature(name: "save", argumentLabels: ["note"])

    private static func table(_ sources: String...) -> EffectSymbolTable {
        var table = EffectSymbolTable()
        for source in sources { table.merge(source: Parser.parse(source: source)) }
        return table
    }

    @Test("It is what the call reaches, in any file and either order")
    func acrossFiles() {
        let other = "func save(note: String) {}"
        let forced = FunctionSignature(name: "save", argumentLabels: ["note", "force"])
        for table in [Self.table(Self.declared, other), Self.table(other, Self.declared)] {
            #expect(table.effect(for: Self.call) == nil)
            #expect(table.declaration(matching: CallSiteShape(signature: Self.call)) == nil)
            #expect(table.effect(for: forced) == .idempotent)
        }
    }

    @Test("One that the call can't reach, or that Swift doesn't prefer, doesn't count", arguments: [
        "struct Notes { var save: (_ note: String) -> Void }",
        "func run() { func save(note: String) {} }",
        "struct Notes { init() { func save(note: String) {} } }",
        "@available(*, unavailable, renamed: \"save(note:force:)\") func save(note: String) {}",
        "@available(*, unavailable) func save(note: String) {}",
        "@_disfavoredOverload func save(note: String) {}",
    ])
    func notPreferred(other: String) {
        let table = Self.table(Self.declared, other)
        #expect(table.effect(for: Self.call) == .idempotent)
        #expect(table.declaration(matching: CallSiteShape(signature: Self.call)) != nil)
    }

    @Test("Other attributes make no difference", arguments: [
        "@available(iOS, unavailable) func save(note: String) {}",
        "@available(*, deprecated, message: \"unavailable\") func save(note: String) {}",
        "@available(macOS 14, *) func save(note: String) {}",
        "@MainActor @discardableResult func save(note: String) -> Int { 1 }",
        "struct Notes { func save(note: String) {} }",
    ])
    func otherAttributes(other: String) {
        #expect(Self.table(Self.declared, other).effect(for: Self.call) == nil)
    }

    @Test("One that needs a default value too doesn't count")
    func alsoNeedsDefault() {
        let other = "func save(note: String, later: Bool = false) {}"
        #expect(Self.table(Self.declared, other).effect(for: Self.call) == .idempotent)
    }

    @Test("Beside an annotated one with its signature it doesn't count")
    func sameSignature() {
        let exact = "struct Card {\n/// @lint.effect observational\nfunc save(note: String) {}\n}\n"
        let other = "struct Cash { func save(note: String) {} }"
        #expect(Self.table(Self.declared, exact, other).effect(for: Self.call) == .observational)
        let found = Self.table(exact, other).declaration(matching: CallSiteShape(signature: Self.call))
        #expect(found?.signature == Self.call)
    }

    @Test("A trailing closure has no label, so its call fits no signature exactly")
    func trailingClosure() {
        let table = Self.table(
            "/// @lint.effect idempotent\nfunc run(later: Bool = false, action: () -> Void) {}",
            "func run(_ count: Int) {}"
        )
        let signature = FunctionSignature(name: "run", argumentLabels: ["_"])
        #expect(table.effect(for: CallSiteShape(signature: signature, trailingClosureCount: 1)) == .idempotent)
    }

    /// `run { }` is still looked up as `run(_:)` in body inference (#44), which an unannotated `run(_: Int)` has too.
    @Test("Body inference of a call with a trailing closure is as it was", arguments: [
        // Swift calls the annotated one.
        ("""
        /// @lint.effect non_idempotent
        func run(later: Bool = false, _ body: () -> Void) {}
        func run(_ count: Int) { ok() }
        """, Effect.nonIdempotent, Effect.nonIdempotent),
        ("""
        /// @lint.effect non_idempotent
        func run(_ body: () -> Void) {}
        /// @lint.effect idempotent
        func run(later: Bool = false, action: () -> Void) {}
        """, .nonIdempotent, .nonIdempotent),
        // Swift calls the unannotated one, so the caller mustn't be found idempotent.
        ("""
        /// @lint.effect idempotent
        func run(later: Bool = false, action: () -> Void) {}
        func run(action: () -> Void) { charge() }
        """, nil, nil),
        ("""
        /// @lint.effect idempotent
        func run(later: Bool = false, action: () -> Void) {}
        func run(_ body: () -> Void) { charge() }
        """, nil, .nonIdempotent),
    ])
    func trailingClosureInBody(functions: String, singleHop: Effect?, multiHop: Effect?) {
        let source = Parser.parse(source: """
            /// @lint.effect idempotent
            func ok() {}
            /// @lint.effect non_idempotent
            func charge() {}
            \(functions)
            func go() { run { } }
            """)
        for (hops, expected) in [(false, singleHop), (true, multiHop)] {
            var table = EffectSymbolTable.build(from: source)
            table.applyBodyInference(to: [source], multiHop: hops) { _ in nil }
            #expect(table.upwardInferredEffect(for: FunctionSignature(name: "go", argumentLabels: [])) == expected)
        }
    }

    @Test("Body inference uses what its own body shows")
    func bodyInference() {
        let source = Parser.parse(source: """
            \(Self.declared)
            /// @lint.effect non_idempotent
            func charge() {}
            func save(note: String) { charge() }
            func shop() { save(note: "a") }
            """)
        var table = EffectSymbolTable.build(from: source)
        table.applyBodyInference(to: [source], multiHop: true) { _ in nil }
        #expect(table.lookupWithProvenance(for: Self.call)?.0 == .nonIdempotent)
        #expect(table.upwardInferredEffect(for: FunctionSignature(name: "shop", argumentLabels: [])) == .nonIdempotent)
    }
}
