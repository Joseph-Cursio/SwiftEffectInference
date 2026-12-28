import SwiftEffectInference
import SwiftParser
import Testing

/// `declaration(matching:)` where several annotated functions could take the call.
/// https://github.com/Joseph-Cursio/SwiftEffectInference/issues/99
@Suite("EffectSymbolTable — the declaration behind a call")
struct DeclarationMatchingTests {

    /// The declaration found for a call without trailing closures, whatever order the functions come in.
    private static func found(_ functions: [String], _ name: String, _ labels: String...) throws -> DeclarationShape? {
        let call = CallSiteShape(signature: FunctionSignature(name: name, argumentLabels: labels))
        func answer(_ ordered: [String]) -> DeclarationShape? {
            EffectSymbolTable.build(from: Parser.parse(source: ordered.joined(separator: "\n")))
                .declaration(matching: call)
        }
        let shape = answer(functions)
        try #require(answer(functions.reversed()) == shape)
        return shape
    }

    private static let exact = "/// @lint.effect idempotent\nfunc save(note: String) {}"
    private static let defaulted = "/// @lint.effect non_idempotent\nfunc save(note: String, force: Bool = false) {}"

    @Test("One that fits exactly is preferred to one that needs a default value")
    func exactIsPreferred() throws {
        let functions = [Self.exact, Self.defaulted]
        #expect(try Self.found(functions, "save", "note")?.signature.description == "save(note:)")
        #expect(try Self.found(functions, "save", "note", "force")?.signature.description == "save(note:force:)")
    }

    @Test("Declarations of one shape count as one", arguments: ["idempotent", "non_idempotent"])
    func sameShape(effect: String) throws {
        let functions = [Self.exact, "struct Cash {\n/// @lint.effect \(effect)\nfunc save(note: String) {}\n}"]
        #expect(try Self.found(functions, "save", "note")?.signature.description == "save(note:)")
        #expect(try Self.found(functions + [Self.defaulted], "save", "note")?.parameters.count == 1)
    }

    /// What the method is for: seeing that the call took the key's default value.
    @Test("A key left out is seen when two types declare the function alike")
    func omittedKey() throws {
        let types = ["Card", "Cash"].map { type in
            """
            struct \(type) {
                /// @lint.effect externally_idempotent(by: key)
                func charge(amount: Int, key: String = "") {}
            }
            """
        }
        let key = try Self.found(types, "charge", "amount")?.parameters.last
        #expect(key == DeclarationShape.Parameter(label: "key", hasDefault: true))
    }

    @Test("Different shapes that fit equally well are still ambiguous", arguments: [
        // Both need a default value.
        [defaulted, "/// @lint.effect non_idempotent\nfunc save(note: String, tag: Int = 0) {}"],
        // The same name and labels, but only one can go without its argument.
        [exact, "/// @lint.effect idempotent\nfunc save(note: String = \"\") {}"],
    ])
    func differentShapes(functions: [String]) throws {
        #expect(try Self.found(functions, "save", "note") == nil)
    }

    /// The first trailing closure has no label at the call, so `run { }` looks like `run(_:)`.
    @Test("A call with a trailing closure fits no function exactly")
    func trailingClosure() {
        let table = EffectSymbolTable.build(from: Parser.parse(source: """
            /// @lint.effect idempotent
            func run(_ body: () -> Void) {}
            /// @lint.effect idempotent
            func run(later: Bool = false, action: () -> Void) {}
            """))
        let call = FunctionSignature(name: "run", argumentLabels: ["_"])
        #expect(table.declaration(matching: CallSiteShape(signature: call, trailingClosureCount: 1)) == nil)
        #expect(table.declaration(matching: CallSiteShape(signature: call))?.signature == call)
    }
}
