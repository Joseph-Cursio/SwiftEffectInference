@testable import SwiftEffectInference
import SwiftParser
import SwiftSyntax
import Testing

/// `@SwiftIdempotency.Idempotent` is the same macro as `@Idempotent`, and declares the same.
@Suite("Attributes with their module in front")
struct QualifiedAttributeTests {
    private static func declaration<Declaration: DeclSyntaxProtocol>(
        _ source: String,
        as type: Declaration.Type
    ) throws -> Declaration {
        let statement = try #require(Parser.parse(source: source).statements.first)
        return try #require(statement.item.as(type))
    }

    @Test("Each effect's attribute is read with a module in front", arguments: [
        ("Pure", Effect.pure),
        ("Observational", .observational),
        ("Idempotent", .idempotent),
        ("Idempotent()", .idempotent),
        ("ExternallyIdempotent", .externallyIdempotent(keyParameter: nil)),
        ("ExternallyIdempotent(by: \"key\")", .externallyIdempotent(keyParameter: "key")),
        ("NonIdempotent", .nonIdempotent),
    ])
    func eachEffect(attribute: String, expected: Effect) throws {
        for module in ["SwiftIdempotency.", "SwiftIdempotency::", "OurMarkers."] {
            let function = try Self.declaration(
                "@\(module)\(attribute) func save(key: String) {}",
                as: FunctionDeclSyntax.self
            )
            #expect(EffectAnnotationParser.parseEffect(declaration: function) == expected, "\(function)")
            let variable = try Self.declaration(
                "@\(module)\(attribute) var save: () -> Void { {} }",
                as: VariableDeclSyntax.self
            )
            #expect(EffectAnnotationParser.parseEffect(declaration: variable) == expected, "\(variable)")
        }
    }

    @Test("Only the last name counts", arguments: [
        "Idempotent.Marker", "SwiftIdempotency.idempotent", "SwiftIdempotency.IdempotencyTests",
    ])
    func otherNames(attribute: String) throws {
        let function = try Self.declaration("@\(attribute) func save() {}", as: FunctionDeclSyntax.self)
        #expect(EffectAnnotationParser.parseEffect(declaration: function) == nil)
    }

    @Test("It agrees or disagrees with a doc comment as the short form does", arguments: [
        ("idempotent", Effect.idempotent),
        ("non_idempotent", nil),
    ])
    func besideDocComment(tier: String, expected: Effect?) throws {
        let source = "/// @lint.effect \(tier)\n@SwiftIdempotency.Idempotent\nfunc save() {}"
        let function = try Self.declaration(source, as: FunctionDeclSyntax.self)
        #expect(EffectAnnotationParser.parseEffect(declaration: function) == expected)
    }

    @Test("A project's own names can have a module in front too")
    func ownNames() throws {
        let parser = EffectAnnotationParser(recognition: .init(
            idempotent: ["Retryable"],
            nonIdempotent: [],
            observational: [],
            externallyIdempotent: []
        ))
        let own = try Self.declaration("@OurMarkers.Retryable func save() {}", as: FunctionDeclSyntax.self)
        let shipped = try Self.declaration("@SwiftIdempotency.Idempotent func save() {}", as: FunctionDeclSyntax.self)
        #expect(parser.parseEffect(declaration: own) == .idempotent)
        #expect(parser.parseEffect(declaration: shipped) == nil)
    }

    @Test("So can the two that aren't effects")
    func otherClaims() throws {
        let unknown = try Self.declaration("@SwiftIdempotency.EffectUnknown func f() {}", as: FunctionDeclSyntax.self)
        let clock = try Self.declaration(
            "@SwiftIdempotency.ClockDeterministic func f() async {}",
            as: FunctionDeclSyntax.self
        )
        #expect(EffectAnnotationParser.declaresUnknownEffect(declaration: unknown))
        #expect(!EffectAnnotationParser.isClockDeterministic(declaration: unknown))
        #expect(EffectAnnotationParser.isClockDeterministic(declaration: clock))
        #expect(!EffectAnnotationParser.declaresUnknownEffect(declaration: clock))
    }
}
