@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// A function whose name is a keyword is declared in backticks and, after a dot, called without
/// them: `` func `repeat`() `` and `x.repeat()`. A signature kept the spelling it was written in,
/// so the two never matched and an annotation on the declaration silently never landed.
@Suite("A signature is the same with or without backticks")
struct BacktickedSignatureTests {

    private final class CallFinder: SyntaxVisitor {
        var calls: [FunctionCallExprSyntax] = []

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            calls.append(node)
            return .visitChildren
        }
    }

    private func firstCall(in tree: SourceFileSyntax) throws -> FunctionCallExprSyntax {
        let finder = CallFinder(viewMode: .sourceAccurate)
        finder.walk(tree)
        return try #require(finder.calls.first)
    }

    /// The effect the table built from `declaration` gives `call`.
    private func effect(declared declaration: String, called call: String) throws -> Effect? {
        let tree = Parser.parse(source: "\(declaration)\nfunc caller() { \(call) }")
        try #require(!tree.hasError, "\(declaration) / \(call)")
        let shape = try #require(CallSiteShape.from(call: try firstCall(in: tree)))
        return EffectSymbolTable.build(from: tree).effect(for: shape)
    }

    @Test("an annotated function is found, whichever side has the backticks", arguments: [
        ("func `repeat`() {}", "x.repeat()"),
        ("func `repeat`() {}", "x.`repeat`()"),
        ("func send() {}", "x.`send`()"),
        // Labels, written plain in either place or escaped in either place.
        ("func wait(`for` id: Int) {}", "x.wait(for: 1)"),
        ("func wait(for id: Int) {}", "x.wait(`for`: 1)"),
        // Neither an omitted default nor a trailing closure gets in the way.
        ("func `repeat`(`in` a: Int = 0, then: () -> Void) {}", "x.repeat { }"),
        ("func run(_ a: () -> Void, `else` b: () -> Void) {}", "x.run { } else: { }"),
    ])
    func declaredEffect(declaration: String, call: String) throws {
        #expect(try effect(declared: "@NonIdempotent " + declaration, called: call) == .nonIdempotent)
    }

    @Test("an annotated closure property is found by its name and its labels", arguments: [
        ("var `default`: (Int) -> Void", "x.default(1)"),
        ("var search: (_ `in`: Int) -> Void", "x.search(in: 1)"),
        ("var search: (`in`: Int) -> Void", "x.search(in: 1)"),
    ])
    func closureProperty(property: String, call: String) throws {
        let declaration = "struct Client {\n/// @lint.effect non_idempotent\n\(property)\n}"
        #expect(try effect(declared: declaration, called: call) == .nonIdempotent)
    }

    @Test("two spellings of one signature collide like any other pair")
    func collision() throws {
        let source = "@Idempotent func send() {}\nextension X { @NonIdempotent func `send`() {} }"
        #expect(try effect(declared: source, called: "x.send()") == nil)
    }

    @Test("a name that means something else in backticks stays apart", arguments: [
        // `x.init()` constructs; only x.`init`() calls the method.
        ("func `init`() {}", "x.init()"),
        ("func `self`() {}", "x.self()"),
        // A raw identifier is a name of its own.
        ("func `send now`() {}", "x.send()"),
    ])
    func distinctNames(declaration: String, call: String) throws {
        #expect(try effect(declared: "@NonIdempotent " + declaration, called: call) == nil)
    }

    @Test("and is still found when it is called by that name", arguments: [
        ("func `init`() {}", "x.`init`()"),
        ("func `send now`() {}", "x.`send now`()"),
    ])
    func distinctNamesFound(declaration: String, call: String) throws {
        #expect(try effect(declared: "@NonIdempotent " + declaration, called: call) == .nonIdempotent)
    }

    @Test("an effect inferred from a body is found by its caller")
    func inferredEffect() throws {
        let tree = Parser.parse(source: """
        @NonIdempotent func `repeat`() {}
        func `defer`() { x.repeat() }
        func caller() { x.defer() }
        """)
        var table = EffectSymbolTable.build(from: tree)
        table.applyBodyInference(to: [tree], multiHop: true) { _ in nil }
        let inferred = table.upwardInferredEffect(for: FunctionSignature(name: "caller", argumentLabels: []))
        #expect(inferred == .nonIdempotent)
    }

    @Test("a call's name is read without its backticks", arguments: [
        ("`create`(x)", "create(x)"),
        ("logger.`info`(x)", "logger.info(x)"),
        ("`logger`.info(x)", "logger.info(x)"),
        ("`JSONDecoder`()", "JSONDecoder()"),
        ("`JSONDecoder`.init()", "JSONDecoder.init()"),
    ])
    func heuristic(escaped: String, plain: String) throws {
        let imports: Set<String> = ["Foundation"]
        let expected = try #require(
            CallSiteEffectInferrer.infer(call: try firstCall(in: Parser.parse(source: plain)), imports: imports)
        )
        let call = try firstCall(in: Parser.parse(source: escaped))
        #expect(CallSiteEffectInferrer.infer(call: call, imports: imports) == expected)
    }

    @Test("a method named init is not the type's initializer")
    func escapedInitMember() throws {
        let call = try firstCall(in: Parser.parse(source: "JSONDecoder.`init`()"))
        #expect(CallSiteEffectInferrer.infer(call: call, imports: ["Foundation"]) == nil)
    }

    @Test("a receiver declared in backticks resolves to its type", arguments: [
        "struct S { var `default`: [Int]; func f() { self.default.append(1) } }",
        "struct S { var `default`: [Int]; func f() { `default`.append(1) } }",
        "func f(`in` items: [Int]) { `items`.append(1) }",
        "func f() { let `items` = [1]; items.append(1) }",
        "func f(items: `Array`<Int>) { items.append(1) }",
    ])
    func receiver(source: String) throws {
        let call = try firstCall(in: Parser.parse(source: source))
        #expect(ReceiverShapes.resolve(receiverOf: call) == .stdlibCollection("Array"), "\(source)")
    }

    @Test("a local type shadows the standard library's, however the caller recorded it", arguments: [
        "Set", "`Set`",
    ])
    func localTypeShadows(recorded: String) throws {
        for source in ["Set().insert(1)", "`Set`().insert(1)"] {
            let call = try firstCall(in: Parser.parse(source: source))
            #expect(ReceiverShapes.resolve(receiverOf: call, localTypes: [recorded]) == .named("Set"), "\(source)")
        }
    }
}
