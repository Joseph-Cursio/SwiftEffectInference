import Gherkin
import SwiftEffectInference
import SwiftSyntax

/// What a scenario asks an `EffectSymbolTable`: what functions' bodies show.
extension EffectWorld {
    /// What `EffectSymbolTable` worked out about one function or closure from its body.
    struct BodyAnswer {
        let name: String
        /// `upwardInference(for:)`, or nil when nothing was worked out.
        let inference: BodyInference?
    }

    /// `When the effect of every function is inferred from its body`, and the phrases that follow calls into other
    /// functions: an `EffectSymbolTable` of the effects the files declare works out the others. A call to a function it
    /// knows nothing about is guessed by `CallSiteEffectInferrer`, with the modules that call's file imports.
    /// - Parameters:
    ///   - following: Whether it goes through the files more than once.
    ///   - maxHops: How many more times it goes through them at most, or nil for the library's own limit.
    func inferBodies(following: Bool, maxHops: Int? = nil) throws {
        let sources = try requireFiles()
        var inferred = Self.table(of: sources)
        let frameworks = enabledFrameworks
        let guess = { (call: FunctionCallExprSyntax, source: SourceFileSyntax) in
            CallSiteEffectInferrer.infer(
                call: call, imports: ImportCollector.imports(in: source), enabledFrameworks: frameworks
            )
        }
        if let maxHops {
            inferred.applyBodyInference(
                to: sources, multiHop: following, maxHops: maxHops, heuristicEffectForCall: guess
            )
        } else {
            inferred.applyBodyInference(to: sources, multiHop: following, heuristicEffectForCall: guess)
        }
        bodies = sources.flatMap { source in
            let finder = SyntaxFinder.Annotated(viewMode: .sourceAccurate)
            finder.walk(source)
            return finder.declarations.compactMap { Self.bodyAnswer(about: $0, from: inferred) }
        }
    }

    /// The first file and those added to it.
    private func requireFiles() throws -> [SourceFileSyntax] {
        [try requireFile()] + otherFiles
    }

    func requireBodies() throws -> [BodyAnswer] {
        guard let bodies else {
            throw StepFailure("No bodies were looked at yet: a When step about them comes first.")
        }
        return bodies
    }

    /// What `table` worked out about a function, or about a variable that holds a closure. Nil for any other variable.
    private static func bodyAnswer(about declaration: DeclSyntax, from table: EffectSymbolTable) -> BodyAnswer? {
        if let function = declaration.as(FunctionDeclSyntax.self) {
            let signature = FunctionSignature.from(declaration: function)
            return BodyAnswer(name: function.name.text, inference: table.upwardInference(for: signature))
        }
        guard let variable = declaration.as(VariableDeclSyntax.self),
              let binding = variable.bindings.first,
              binding.initializer?.value.is(ClosureExprSyntax.self) == true,
              let pattern = binding.pattern.as(IdentifierPatternSyntax.self) else {
            return nil
        }
        let signature = FunctionSignature.from(declaration: variable)
        return BodyAnswer(
            name: pattern.identifier.text,
            inference: signature.flatMap { table.upwardInference(for: $0) }
        )
    }

    private static func table(of sources: [SourceFileSyntax]) -> EffectSymbolTable {
        var table = EffectSymbolTable()
        for source in sources { table.merge(source: source) }
        return table
    }
}
