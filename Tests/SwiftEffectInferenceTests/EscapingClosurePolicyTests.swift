import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// The policy as a consumer sees it, hence without `@testable`. `BodyEffectInferrerTests` has the spellings of a task.
@Suite("EscapingClosurePolicy")
struct EscapingClosurePolicyTests {
    private static func call(_ source: String) throws -> FunctionCallExprSyntax {
        let statement = try #require(Parser.parse(source: source).statements.first)
        return try #require(statement.item.as(FunctionCallExprSyntax.self), "\(source) isn't a call")
    }

    @Test("A boundary call's closure is escaping, wherever it is written", arguments: [
        ("Task { save() }", true),
        ("Task(operation: { save() })", true),
        ("Task.init { save() }", true),
        ("Task<Void, Never> { save() }", true),
        ("Task.immediate { save() }", true),
        ("Task.detached { save() }", true),
        ("withTaskGroup(of: Void.self) { save() }", true),
        ("withThrowingTaskGroup(of: Void.self) { save() }", true),
        ("withDiscardingTaskGroup { save() }", true),
        ("withThrowingDiscardingTaskGroup { save() }", true),
        ("text.task { save() }", true),
        ("Report.init { save() }", false),
        ("DispatchQueue.main.async { save() }", false),
        ("items.forEach { save() }", false),
        ("{ save() }()", false),
    ])
    func boundary(source: String, expected: Bool) throws {
        let call = try Self.call(source)
        #expect(EscapingClosurePolicy.isBoundary(call) == expected)
        guard let closure = call.trailingClosure ?? call.arguments.last?.expression.as(ClosureExprSyntax.self) else {
            return
        }
        #expect(EscapingClosurePolicy.isEscaping(closure) == expected)
    }

    @Test("Only the nearest call counts")
    func nearestCall() throws {
        let task = try Self.call("Task { items.forEach { save() } }")
        let outer = try #require(task.trailingClosure)
        let inner = try #require(outer.statements.first?.item.as(FunctionCallExprSyntax.self)?.trailingClosure)
        #expect(EscapingClosurePolicy.isEscaping(outer))
        #expect(!EscapingClosurePolicy.isEscaping(inner))
    }

    @Test("A closure in no call isn't escaping")
    func noCall() throws {
        let statement = try #require(Parser.parse(source: "let save = { }").statements.first)
        let closure = try #require(statement.item.as(VariableDeclSyntax.self)?.closureInitializer)
        #expect(!EscapingClosurePolicy.isEscaping(closure))
    }
}
