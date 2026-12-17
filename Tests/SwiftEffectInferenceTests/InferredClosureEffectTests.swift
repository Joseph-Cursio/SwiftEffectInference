import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// A closure's `throws` and `async` are usually never written.
///
/// Swift infers them from the body, so a closure that propagates an error or suspends says so nowhere
/// in its signature, and reading the signature alone judged `items.map { try parse($0) }` pure (#39).
/// Which shapes Swift infers an effect for was checked against the compiler, one body at a time.
@Suite("Closure effects Swift infers")
struct InferredClosureEffectTests {

    /// Why the closure with this body, taking `x`, is refuted.
    private func refutation(ofBody body: String) throws -> PurityRefutation? {
        let tree = Parser.parse(source: "let f = { (x: Int) -> Int in \(body) }")
        #expect(tree.hasError == false, "\(body)")
        let binding = try #require(tree.statements.first?.item.as(VariableDeclSyntax.self)?.bindings.first)
        let closure = try #require(binding.initializer?.value.as(ClosureExprSyntax.self))
        let inferrer = PurityInferrer()
        let refutation = inferrer.refutation(for: closure)
        #expect(inferrer.isPure(closure) == (refutation == nil), "\(body)")
        return refutation
    }

    // MARK: - Throwing

    @Test("an uncaught `try` refutes, as it does in a throwing function", arguments: [
        "try parse(x)",
        "try x.process.run()",
        "guard x > 0 else { return 0 }; return try parse(x)",
        "do { return try parse(x) } catch is ParseError { return 0 }",
        "do { return try parse(x) } catch let error as ParseError { return error.code }",
        "do { return try parse(x) } catch ParseError.bad { return 0 }",
        "do { return try parse(x) } catch let error where x > 0 { return error.code }",
        "do { return try parse(x) } catch where x > 0 { return 0 }",
        "do { return 1 } catch { return try parse(x) }",
        "do { return try parse(x) }",
        "let g = { [y = try parse(x)] in y }; return g()",
        "\n#if DEBUG\nreturn try parse(x)\n#endif\nreturn 0\n",
    ])
    func uncaughtTry(body: String) throws {
        #expect(try refutation(ofBody: body) == .propagatedTry, "\(body)")
    }

    @Test("an uncaught `throw` of its own refutes", arguments: [
        "throw ParseError.bad",
        "guard let value = table[x] else { throw ParseError.bad }; return value",
        "switch x { case 0: throw ParseError.bad; default: return x }",
        "do { throw ParseError.bad } catch is OtherError { return 0 }",
        "do { return try parse(x) } catch { throw ParseError.bad }",
        "do throws(ParseError) { throw .bad } catch .bad { return 0 }",
    ])
    func uncaughtThrow(body: String) throws {
        #expect(try refutation(ofBody: body) == .uncaughtThrow, "\(body)")
    }

    @Test("a closure that handles every error doesn't throw, so it stays pure", arguments: [
        "(try? parse(x)) ?? 0",
        "do { return try parse(x) } catch { return 0 }",
        "do { throw ParseError.bad } catch { return 0 }",
        "do { return try parse(x) } catch let error { return error.code }",
        "do { return try parse(x) } catch _ { return 0 }",
        "do { return try parse(x) } catch is ParseError { return 0 } catch { return 1 }",
        "do { return try parse(x) } catch is ParseError, _ { return 0 }",
        "do { do { return try parse(x) } catch is ParseError { return 1 } } catch { return 0 }",
    ])
    func handledError(body: String) throws {
        #expect(try refutation(ofBody: body) == nil, "\(body)")
    }

    /// Leaving a `try?` or a caught `do` has to restore what surrounds it.
    @Test("handling one error doesn't handle the next", arguments: [
        "let y = (try? parse(x)) ?? 0; return try parse(y)",
        "do { _ = try parse(x) } catch { }; return try parse(x)",
    ])
    func handlingEnds(body: String) throws {
        #expect(try refutation(ofBody: body) == .propagatedTry, "\(body)")
    }

    // MARK: - Suspending

    @Test("anything that suspends refutes, its errors handled or not", arguments: [
        "await fetch(x)",
        "try await fetch(x)",
        "(try? await fetch(x)) ?? 0",
        "do { return try await fetch(x) } catch { return 0 }",
        "async let y = fetch(x); return 0",
        "for await y in values { return y }; return 0",
        "do { for try await y in values { return y } } catch { }; return 0",
    ])
    func suspension(body: String) throws {
        #expect(try refutation(ofBody: body) == .inferredAsync, "\(body)")
    }

    // MARK: - What isn't the closure's own

    @Test("an effect inside something the closure only declares is not the closure's", arguments: [
        "let g = { try parse(x) }; return 0",
        "let g = { await fetch(x) }; return 0",
        "let g = { throw ParseError.bad }; return 0",
        "func g() async throws -> Int { try await fetch(x) }; return 0",
        "var y: Int { get async throws { try await fetch(x) } }; return 0",
        "struct S { init() throws { throw ParseError.bad } }; return 0",
    ])
    func nestedDeclaration(body: String) throws {
        #expect(try refutation(ofBody: body) == nil, "\(body)")
    }

    // MARK: - Which reason wins

    @Test("a reason that names what the closure does comes before an effect Swift infers", arguments: [
        ("print(x); return try parse(x)", PurityRefutation.sideEffectMarker("print")),
        ("total += try parse(x); return 0", .mutatesCapturedState("total")),
        ("total += await fetch(x); return 0", .mutatesCapturedState("total")),
        ("try! parse(x)", .partiality(.forcedTry)),
        ("if x < 0 { throw ParseError.bad }; return try parse(x)", .uncaughtThrow),
        ("let y = try parse(x); throw ParseError.bad(y)", .propagatedTry),
    ])
    func order(body: String, expected: PurityRefutation) throws {
        #expect(try refutation(ofBody: body) == expected, "\(body)")
    }
}
