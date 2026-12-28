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

    @Test("Only a call with nothing in front has no receiver", arguments: [
        ("send(x)", "send", CallSiteEffectInferrer.Receiver.absent),
        (".send(x)", "send", .absent),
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

    @Test("send is the reducer's only when nothing is in front of it", arguments: [
        ("send(x)", Effect.idempotent),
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
        ("user?.save(on: db)", Effect.nonIdempotent),
        ("user!.save(on: db)", .nonIdempotent),
        ("User(name: x).save(on: db)", .nonIdempotent),
        ("users[0].save(on: db)", .nonIdempotent),
        ("User.query(on: db).filter(x).delete()", .nonIdempotent),
    ])
    func fluentVerbs(source: String, expected: Effect?) throws {
        #expect(CallSiteEffectInferrer.infer(call: try Self.call(source), imports: ["Fluent"]) == expected)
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
