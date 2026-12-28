@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// How `CallSiteEffectInferrer` tells a call without a receiver from one whose receiver has no name of its own, such as
/// `makeMailer().send(letter)`.
@Suite("CallSiteEffectInferrer receivers")
struct CallSiteReceiverTests {
    /// The call that `source` is. Fails the test if it is anything else.
    private static func call(_ source: String) throws -> FunctionCallExprSyntax {
        let statements = Parser.parse(source: source).statements
        return try #require(statements.first?.item.as(FunctionCallExprSyntax.self), "\(source) isn't a call")
    }

    @Test("The receiver is what is in front of the name", arguments: [
        ("send(x)", "send", CallSiteEffectInferrer.Receiver.absent),
        (".send(x)", "send", .implicitType),
        (".shared.send(x)", "send", .named("shared")),
        (".make().send(x)", "send", .unnamed),
        ("Mailer.init(x)", "Mailer", .absent),
        ("self.init(x)", "self", .absent),
        ("super.init(x)", "init", .unnamed),
        ("mailer.send(x)", "send", .named("mailer")),
        ("app.mailer.send(x)", "send", .named("mailer")),
        ("`default`.send(x)", "send", .named("default")),
        ("mailer?.send(x)", "send", .named("mailer")),
        ("mailer!.send(x)", "send", .named("mailer")),
        ("app?.mailer?.send(x)", "send", .named("mailer")),
        ("mailer??.send(x)", "send", .named("mailer")),
        ("makeMailer().send(x)", "send", .unnamed),
        ("makeMailer()?.send(x)", "send", .unnamed),
        ("app.makeMailer().send(x)", "send", .unnamed),
        ("mailers[0].send(x)", "send", .unnamed),
        ("mailers[0]!.send(x)", "send", .unnamed),
        ("(mailer as! Mailer).send(x)", "send", .unnamed),
        ("{ mailer }().send(x)", "send", .unnamed),
    ])
    func receiver(source: String, callee: String, expected: CallSiteEffectInferrer.Receiver) throws {
        let parts = try #require(CallSiteEffectInferrer.callParts(of: Self.call(source).calledExpression))
        #expect(parts.calleeName == callee)
        #expect(parts.receiver == expected)
    }

    @Test("send is the reducer's only when nothing, or only a dot, is in front of it", arguments: [
        ("send(x)", Effect.idempotent),
        (".send(x)", .idempotent),
        ("mailer?.send(x)", .nonIdempotent),
        ("mailer!.send(x)", .nonIdempotent),
        ("makeMailer().send(x)", .nonIdempotent),
        ("makeMailer()?.send(x)", .nonIdempotent),
        ("mailers[0].send(x)", .nonIdempotent),
        ("(mailer as! Mailer).send(x)", .nonIdempotent),
    ])
    func composableArchitectureSend(source: String, expected: Effect) throws {
        let call = try Self.call(source)
        #expect(CallSiteEffectInferrer.infer(call: call, imports: ["ComposableArchitecture"]) == expected)
    }

    @Test("Fluent's verbs need a receiver, and it needs no name", arguments: [
        ("save(on: db)", nil),
        (".save(on: db)", nil),
        ("user?.save(on: db)", Effect.nonIdempotent),
        ("user!.save(on: db)", .nonIdempotent),
        ("User(name: x).save(on: db)", .nonIdempotent),
        ("users[0].save(on: db)", .nonIdempotent),
        ("User.query(on: db).filter(x).delete()", .nonIdempotent),
    ])
    func fluentVerbs(source: String, expected: Effect?) throws {
        #expect(CallSiteEffectInferrer.infer(call: try Self.call(source), imports: ["Fluent"]) == expected)
    }

    @Test("A name after only a dot says nothing about an effect", arguments: [
        ".update(x)", ".insert(x)", ".sendEmail(to: x)", ".upsert(x)", ".createUser(x)",
    ])
    func implicitType(source: String) throws {
        #expect(CallSiteEffectInferrer.infer(call: try Self.call(source)) == nil)
    }

    /// The first call written in a branch of a postfix `#if` has no base in the syntax tree.
    @Test("A call that starts a postfix #if is on what comes before it", arguments: [
        ("mailer\n#if DEBUG\n.send(x)\n#endif", CallSiteEffectInferrer.Receiver.named("mailer")),
        ("mailer\n#if DEBUG\n.other()\n#else\n.send(x)\n#endif", .named("mailer")),
        ("mailer\n#if DEBUG\n.send(x).then(y)?.last\n#endif", .named("mailer")),
        ("makeMailer()\n#if DEBUG\n.send(x)\n#endif", .unnamed),
        ("mailer\n#if DEBUG\n#if os(macOS)\n.send(x)\n#endif\n#endif", .unnamed),
        ("mailer\n#if DEBUG\n.apply(.send(x))\n#endif", .implicitType),
        ("#if DEBUG\napply(.send(x))\n#endif", .implicitType),
        ("#if DEBUG\nsend(x)\n#endif", .absent),
    ])
    func postfixIf(source: String, expected: CallSiteEffectInferrer.Receiver) throws {
        let finder = SendFinder(viewMode: .sourceAccurate)
        finder.walk(Parser.parse(source: source))
        let call = try #require(finder.call)
        #expect(CallSiteEffectInferrer.callParts(of: call.calledExpression)?.receiver == expected)
        let effect: Effect? = expected == .implicitType ? nil : .nonIdempotent
        #expect(CallSiteEffectInferrer.infer(call: call) == effect)
    }

    private final class SendFinder: SyntaxVisitor {
        var call: FunctionCallExprSyntax?

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            if node.calledExpression.referenceBaseName == "send" { call = node }
            return .visitChildren
        }
    }

    @Test("An unwrapped receiver keeps its name for the rules that go by it", arguments: [
        ("logger?.info(x)", "Logging", Effect.observational, "from logger-shaped receiver `logger.info`"),
        ("decoder!.decode(x)", "Foundation", .idempotent, "from codec-pattern receiver `decoder.decode`"),
        ("app?.post(x)", "Vapor", .idempotent, "from the Vapor primitive `app.post`"),
    ])
    func unwrappedReceiver(source: String, module: String, effect: Effect, reason: String) throws {
        let call = try Self.call(source)
        #expect(CallSiteEffectInferrer.infer(call: call, imports: [module]) == effect)
        #expect(CallSiteEffectInferrer.inferenceReason(for: call, imports: [module]) == reason)
    }

    @Test("A method named like a framework's type doesn't construct it")
    func constructorNameOnReceiver() throws {
        let method = try Self.call("makeFactory().Data(x)")
        let constructor = try Self.call("Data(x)")
        #expect(CallSiteEffectInferrer.infer(call: method, imports: ["Foundation"]) == nil)
        #expect(CallSiteEffectInferrer.infer(call: constructor, imports: ["Foundation"]) == .idempotent)
    }
}
