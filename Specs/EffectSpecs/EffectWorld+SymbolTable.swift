import Gherkin
import SwiftEffectInference
import SwiftSyntax

/// What a scenario asks an `EffectSymbolTable`: about functions' bodies, the table itself, and calls.
extension EffectWorld {
    /// What `EffectSymbolTable` worked out about one function or closure from its body.
    struct BodyAnswer {
        let name: String
        /// `upwardInference(for:)`, or nil when nothing was worked out.
        let inference: BodyInference?
    }

    /// What an `EffectSymbolTable` answers about one signature.
    struct SymbolAnswer {
        /// The function's name and labels: `pay(amount:)`.
        let signature: String
        /// `lookupWithProvenance(for:)`.
        let effect: Effect
        let provenance: EffectProvenance
    }

    /// What an `EffectSymbolTable` answers about one call.
    struct LookupAnswer {
        /// The whole call, as written.
        let call: String
        /// `effect(for:)`, or nil when no function that declares an effect fits.
        let effect: Effect?
        /// `declaration(matching:)`, or nil when none fits or several do.
        let declaration: FunctionSignature?
    }

    /// `When the effect of every function is inferred from its body`, and the phrases that follow calls into other
    /// functions: an `EffectSymbolTable` of the effects the files declare works out the others. A call to a function it
    /// knows nothing about is guessed by `CallSiteEffectInferrer`, with the modules that call's file imports.
    /// - Parameters:
    ///   - following: Whether it goes through the files more than once.
    ///   - maxHops: How many more times it goes through them at most, or nil for the library's own limit.
    ///   - budget: How much time it has, or nil for the library's own limit.
    ///   - guessing: Whether `CallSiteEffectInferrer` is asked at all.
    func inferBodies(
        following: Bool, maxHops: Int? = nil, budget: Duration? = nil, guessing: Bool = true
    ) throws {
        let sources = try requireFiles()
        var inferred = Self.table(of: sources)
        let frameworks = enabledFrameworks
        let guess = { (call: FunctionCallExprSyntax, source: SourceFileSyntax) in
            guessing ? CallSiteEffectInferrer.infer(
                call: call, imports: ImportCollector.imports(in: source), enabledFrameworks: frameworks
            ) : nil
        }
        if let maxHops {
            inferred.applyBodyInference(
                to: sources, multiHop: following, maxHops: maxHops, heuristicEffectForCall: guess
            )
        } else if let budget {
            inferred.applyBodyInference(
                to: sources, multiHop: following, wallClockBudget: budget, heuristicEffectForCall: guess
            )
        } else {
            inferred.applyBodyInference(to: sources, multiHop: following, heuristicEffectForCall: guess)
        }
        table = inferred
        bodies = sources.flatMap { source in
            let finder = SyntaxFinder.Annotated(viewMode: .sourceAccurate)
            finder.walk(source)
            return finder.declarations.compactMap { Self.bodyAnswer(about: $0, from: inferred) }
        }
    }

    /// `When the symbol table is built`: an `EffectSymbolTable` of the effects the files declare.
    func buildSymbolTable() throws {
        table = Self.table(of: try requireFiles())
    }

    /// Every signature the table has an effect for, in alphabetical order: those with a declared effect, and those of
    /// the functions and closures in the files.
    func symbols() throws -> [SymbolAnswer] {
        let table = try requireTable()
        let declarations = try requireFiles().flatMap { source in
            let finder = SyntaxFinder.Annotated(viewMode: .sourceAccurate)
            finder.walk(source)
            return finder.declarations
        }
        let signatures = declarations.compactMap { declaration in
            if let function = declaration.as(FunctionDeclSyntax.self) {
                return FunctionSignature.from(declaration: function)
            }
            return declaration.as(VariableDeclSyntax.self).flatMap(FunctionSignature.from(declaration:))
        }
        return Set(signatures).union(table.entriesBySignature.keys)
            .sorted { $0.description < $1.description }
            .compactMap { signature in
                table.lookupWithProvenance(for: signature).map { effect, provenance in
                    SymbolAnswer(signature: signature.description, effect: effect, provenance: provenance)
                }
            }
    }

    /// What the table answers about each call in the files, in the order of the files.
    func lookups() throws -> [LookupAnswer] {
        let table = try requireTable()
        return try requireFiles().flatMap { source in
            let finder = SyntaxFinder.Calls(viewMode: .sourceAccurate)
            finder.walk(source)
            return finder.calls.map { call in
                let shape = CallSiteShape.from(call: call)
                return LookupAnswer(
                    call: call.trimmedDescription,
                    effect: shape.flatMap { table.effect(for: $0) },
                    declaration: shape.flatMap { table.declaration(matching: $0) }?.signature
                )
            }
        }
    }

    /// The first file and those added to it.
    func requireFiles() throws -> [SourceFileSyntax] {
        [try requireFile()] + otherFiles
    }

    private func requireTable() throws -> EffectSymbolTable {
        guard let table else {
            throw StepFailure("No symbol table yet: \"the symbol table is built\" comes first.")
        }
        return table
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
