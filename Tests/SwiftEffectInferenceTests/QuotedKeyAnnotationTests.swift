@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// A key in quotes in a doc comment, `externally_idempotent(by: "key")`, names the same key as one without, and as the
/// attribute that has to have the quotes.
@Suite("Doc-comment key in quotes")
struct QuotedKeyAnnotationTests {
    private static func effect(of source: String) throws -> Effect? {
        let statement = try #require(Parser.parse(source: source).statements.first)
        return EffectAnnotationParser.parseEffect(declaration: try #require(statement.item.as(FunctionDeclSyntax.self)))
    }

    @Test("The key is what is between the quotes", arguments: [
        ("(by: \"key\")", "key"),
        ("(by:\"key\")", "key"),
        ("( by:  \"key\" )", "key"),
        ("(by: \"idempotency-key\")", "idempotency-key"),
        ("(by: key)", "key"),
        ("(by: \"key\", ttl: 5)", "key"),
        ("(by: \"key) and see \"x\"", nil),
        ("(by: \"a\\\"b\")", nil),
        ("(by: \"\")", nil),
        ("(by: \"key)", nil),
        ("(by: \"", nil),
    ])
    func docCommentKey(qualifier: String, key: String?) throws {
        let source = "/// @lint.effect externally_idempotent\(qualifier)\nfunc charge(key: String) {}"
        #expect(try Self.effect(of: source) == .externallyIdempotent(keyParameter: key))
    }

    @Test("In a block comment, a quote that isn't closed on its line names no key")
    func blockComment() throws {
        let open = "/**\n @lint.effect externally_idempotent(by: \"key)\n See \"x\".\n */\nfunc charge(key: String) {}"
        let closed = "/**\n @lint.effect externally_idempotent(by: \"key\")\n */\nfunc charge(key: String) {}"
        #expect(try Self.effect(of: open) == .externallyIdempotent(keyParameter: nil))
        #expect(try Self.effect(of: closed) == .externallyIdempotent(keyParameter: "key"))
    }

    @Test("The same key in the attribute agrees with it, and another doesn't", arguments: [
        ("\"key\"", "\"key\"", Effect.externallyIdempotent(keyParameter: "key")),
        ("key", "\"key\"", .externallyIdempotent(keyParameter: "key")),
        ("\"idempotency-key\"", "\"idempotency-key\"", .externallyIdempotent(keyParameter: "idempotency-key")),
        ("\"\"", "\"\"", .externallyIdempotent(keyParameter: nil)),
        ("\"key\"", "\"token\"", nil),
    ])
    func besideTheAttribute(docComment: String, attribute: String, expected: Effect?) throws {
        let source = """
        /// @lint.effect externally_idempotent(by: \(docComment))
        @ExternallyIdempotent(by: \(attribute))
        func charge(key: String, token: String) {}
        """
        #expect(try Self.effect(of: source) == expected)
    }
}
