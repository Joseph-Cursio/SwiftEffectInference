import Gherkin
import SwiftEffectInference
import SwiftParser
import SwiftSyntax

/// Collects every function declaration, wherever it is.
private final class FunctionFinder: SyntaxVisitor {
    private(set) var functions: [FunctionDeclSyntax] = []

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        functions.append(node)
        return .visitChildren
    }
}

/// Collects every closure, wherever it is, nested ones included.
private final class ClosureFinder: SyntaxVisitor {
    private(set) var closures: [ClosureExprSyntax] = []

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        closures.append(node)
        return .visitChildren
    }
}

/// Collects every accessor block, wherever it is: that of each computed or observed property, and of each subscript.
private final class AccessorFinder: SyntaxVisitor {
    private(set) var accessors: [AccessorBlockSyntax] = []

    override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
        accessors.append(node)
        return .visitChildren
    }
}

/// Collects every declaration `EffectAnnotationParser` can be asked about, wherever it is: each function, and each
/// `let` or `var`.
private final class AnnotatedFinder: SyntaxVisitor {
    private(set) var declarations: [DeclSyntax] = []

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        declarations.append(DeclSyntax(node))
        return .visitChildren
    }

    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
        declarations.append(DeclSyntax(node))
        return .visitChildren
    }
}

/// Collects every call, wherever it is. In a chain, the last call comes first: `a().b()`, then `a()`.
private final class CallFinder: SyntaxVisitor {
    private(set) var calls: [FunctionCallExprSyntax] = []

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        calls.append(node)
        return .visitChildren
    }
}

/// What one scenario has set up and found. Each scenario gets its own, and nothing in it is shared, so scenarios can
/// run in parallel.
final class EffectWorld {
    /// What a scenario asked about.
    enum Subject: String {
        case function
        case closure
        case property
    }

    /// What `PurityInferrer` says about one function, closure or property.
    struct PurityAnswer {
        /// The function's name, as declared, that of the constant the closure helps define, or the property's.
        let name: String
        /// A closure's or property's is `.pure` or `.refuted`, never `.pureButPartial`.
        let verdict: PurityVerdict
        /// `refutation(for:)`: why the verdict is `.refuted`, or nil when it isn't.
        let refutation: PurityRefutation?
        /// `wholeDomainRefutation(for:)`: why the function isn't pure over its whole domain, or nil when it is. The
        /// library doesn't ask this about a closure or property, so it is nil for one.
        let wholeDomainRefutation: PurityRefutation?
    }

    /// What `EffectAnnotationParser` reads on one function or variable.
    struct DeclaredAnswer {
        let name: String
        /// `parseEffect(declaration:)`, or nil when it reads none.
        let effect: Effect?
        /// `declaresUnknownEffect(declaration:)`.
        let isUnknown: Bool
        /// `isClockDeterministic(declaration:)`.
        let isClockDeterministic: Bool
    }

    /// What `CallSiteEffectInferrer` says about one call.
    struct CallAnswer {
        /// The call as written, up to its arguments: `mailer.send`.
        let name: String
        /// `infer(call:imports:enabledFrameworks:)`, or nil when no rule applies.
        let effect: Effect?
        /// `inferenceReason(for:imports:enabledFrameworks:)`.
        let reason: String?
    }

    /// What `EffectSymbolTable` worked out about one function or closure from its body.
    struct BodyAnswer {
        let name: String
        /// `upwardInference(for:)`, or nil when nothing was worked out.
        let inference: BodyInference?
    }

    /// The file `Given the Swift file:` wrote, parsed.
    private(set) var file: SourceFileSyntax?
    /// The files `And another Swift file:` added, parsed.
    private(set) var otherFiles: [SourceFileSyntax] = []
    /// What `When construction facts are built from the file` built, or nil when it hasn't run.
    private(set) var constructionFacts: ConstructionFacts?
    /// What the `When` step found, one answer for each function, closure or property, in the order of the
    /// file.
    private(set) var purity: (subject: Subject, answers: [PurityAnswer])?

    /// The attributes `Given the attributes that declare an effect are:` lists, or the library's own.
    var recognition = EffectAnnotationParser.AttributeRecognition.default
    /// What `When the annotations are read` found, one answer for each function and variable, in the order of the file.
    private(set) var declared: [DeclaredAnswer]?

    /// The frameworks `Given only the rules for {string} are turned on` names, or nil for all of them.
    var enabledFrameworks: Set<String>?
    /// What `When the effect of every call is inferred` found, one answer for each call, in the order of the file.
    private(set) var calls: [CallAnswer]?

    /// What a `When` step about bodies found, one answer for each function and each closure a `let` or `var` holds, in
    /// the order of the files.
    private(set) var bodies: [BodyAnswer]?

    /// `Given the Swift file:`. Code that doesn't parse fails the step: the parser would repair it, and the library
    /// would judge the repaired code, not the code the scenario shows.
    func write(_ text: String) throws {
        file = try Self.parse(text)
    }

    /// `And another Swift file:`, which only the steps about bodies read.
    func writeAnother(_ text: String) throws {
        _ = try requireFile()
        otherFiles.append(try Self.parse(text))
    }

    /// `When construction facts are built from the file`: the file stands for all of a package's sources.
    func buildConstructionFacts() throws {
        constructionFacts = ConstructionFacts.build(from: [try requireFile()])
    }

    /// `When the purity of every function is inferred`: a `PurityInferrer` asks about each function the file
    /// declares, nested ones and protocol requirements included. It has the construction facts, if they were built.
    func inferPurity() throws {
        let inferrer = PurityInferrer(constructionFacts: constructionFacts ?? .empty)
        let answers = try Self.functions(in: requireFile()).map { function in
            PurityAnswer(
                name: function.name.text,
                verdict: inferrer.verdict(for: function),
                refutation: inferrer.refutation(for: function),
                wholeDomainRefutation: inferrer.wholeDomainRefutation(for: function)
            )
        }
        purity = (.function, answers)
    }

    /// `When the purity of every closure is inferred`: a `PurityInferrer` asks about each closure in the file,
    /// nested ones included. It has the construction facts, if they were built.
    func inferClosurePurity() throws {
        let inferrer = PurityInferrer(constructionFacts: constructionFacts ?? .empty)
        let answers = try Self.closures(in: requireFile()).map { closure in
            PurityAnswer(
                name: try Self.name(of: closure),
                verdict: inferrer.isPure(closure) ? .pure : .refuted,
                refutation: inferrer.refutation(for: closure),
                wholeDomainRefutation: nil
            )
        }
        purity = (.closure, answers)
    }

    /// `When the purity of every property with accessors is inferred`: a `PurityInferrer` asks about each
    /// computed or observed property and each subscript in the file, local ones included. It has the construction
    /// facts, if they were built.
    func inferPropertyPurity() throws {
        let inferrer = PurityInferrer(constructionFacts: constructionFacts ?? .empty)
        let answers = try Self.accessors(in: requireFile()).map { accessor in
            PurityAnswer(
                name: try Self.name(of: accessor),
                verdict: inferrer.isPure(accessor) ? .pure : .refuted,
                refutation: inferrer.refutation(for: accessor),
                wholeDomainRefutation: nil
            )
        }
        purity = (.property, answers)
    }

    /// `When the annotations are read`: an `EffectAnnotationParser` asks about each function and each `let` or `var` in
    /// the file, local ones included.
    func readAnnotations() throws {
        let parser = EffectAnnotationParser(recognition: recognition)
        let finder = AnnotatedFinder(viewMode: .sourceAccurate)
        finder.walk(try requireFile())
        declared = try finder.declarations.map { declaration in
            if let function = declaration.as(FunctionDeclSyntax.self) {
                return DeclaredAnswer(
                    name: function.name.text,
                    effect: parser.parseEffect(declaration: function),
                    isUnknown: parser.declaresUnknownEffect(declaration: function),
                    isClockDeterministic: parser.isClockDeterministic(declaration: function)
                )
            }
            guard let variable = declaration.as(VariableDeclSyntax.self),
                  let pattern = variable.bindings.first?.pattern.as(IdentifierPatternSyntax.self) else {
                throw StepFailure("A declaration has no name for the table: \(declaration)")
            }
            return DeclaredAnswer(
                name: pattern.identifier.text,
                effect: parser.parseEffect(declaration: variable),
                isUnknown: parser.declaresUnknownEffect(declaration: variable),
                isClockDeterministic: parser.isClockDeterministic(declaration: variable)
            )
        }
    }

    /// `When the effect of every call is inferred`: `CallSiteEffectInferrer` asks about each call in the file, with the
    /// modules the file imports.
    func inferCalls() throws {
        let source = try requireFile()
        let imports = ImportCollector.imports(in: source)
        let finder = CallFinder(viewMode: .sourceAccurate)
        finder.walk(source)
        calls = finder.calls.map { call in
            CallAnswer(
                name: call.calledExpression.trimmedDescription,
                effect: CallSiteEffectInferrer.infer(
                    call: call, imports: imports, enabledFrameworks: enabledFrameworks
                ),
                reason: CallSiteEffectInferrer.inferenceReason(
                    for: call, imports: imports, enabledFrameworks: enabledFrameworks
                )
            )
        }
    }

    /// `When the effect of every function is inferred from its body`, and the phrases that follow calls into other
    /// functions: an `EffectSymbolTable` of the effects the files declare works out the others. A call to a function it
    /// knows nothing about is guessed by `CallSiteEffectInferrer`, with the modules that call's file imports.
    /// - Parameters:
    ///   - following: Whether it goes through the files more than once.
    ///   - maxHops: How many more times it goes through them at most, or nil for the library's own limit.
    func inferBodies(following: Bool, maxHops: Int? = nil) throws {
        let sources = [try requireFile()] + otherFiles
        var table = EffectSymbolTable()
        for source in sources { table.merge(source: source) }
        let frameworks = enabledFrameworks
        let guess = { (call: FunctionCallExprSyntax, source: SourceFileSyntax) in
            CallSiteEffectInferrer.infer(
                call: call, imports: ImportCollector.imports(in: source), enabledFrameworks: frameworks
            )
        }
        if let maxHops {
            table.applyBodyInference(
                to: sources, multiHop: following, maxHops: maxHops, heuristicEffectForCall: guess
            )
        } else {
            table.applyBodyInference(to: sources, multiHop: following, heuristicEffectForCall: guess)
        }
        bodies = sources.flatMap { source in
            let finder = AnnotatedFinder(viewMode: .sourceAccurate)
            finder.walk(source)
            return finder.declarations.compactMap { Self.bodyAnswer(about: $0, from: table) }
        }
    }

    func requireFile() throws -> SourceFileSyntax {
        guard let file else {
            throw StepFailure("No Swift file yet: a scenario starts with \"Given the Swift file:\".")
        }
        return file
    }

    func requireConstructionFacts() throws -> ConstructionFacts {
        guard let constructionFacts else {
            throw StepFailure("No construction facts yet: \"construction facts are built from the file\" comes first.")
        }
        return constructionFacts
    }

    func requireDeclared() throws -> [DeclaredAnswer] {
        guard let declared else {
            throw StepFailure("No annotations were read yet: \"the annotations are read\" comes first.")
        }
        return declared
    }

    func requireCalls() throws -> [CallAnswer] {
        guard let calls else {
            throw StepFailure("No calls were looked at yet: \"the effect of every call is inferred\" comes first.")
        }
        return calls
    }

    func requireBodies() throws -> [BodyAnswer] {
        guard let bodies else {
            throw StepFailure("No bodies were looked at yet: a When step about them comes first.")
        }
        return bodies
    }

    func requirePurity() throws -> (subject: Subject, answers: [PurityAnswer]) {
        guard let purity else {
            throw StepFailure("Nothing was inferred yet: a When step comes before this.")
        }
        return purity
    }

    /// The text as Swift, which it has to be without repairs.
    private static func parse(_ text: String) throws -> SourceFileSyntax {
        let parsed = Parser.parse(source: text)
        guard !parsed.hasError else {
            throw StepFailure("The Swift file doesn't parse, so the library would read a repaired version of it.")
        }
        return parsed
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

    /// Every function `file` declares, in the order of the file.
    private static func functions(in file: SourceFileSyntax) -> [FunctionDeclSyntax] {
        let finder = FunctionFinder(viewMode: .sourceAccurate)
        finder.walk(file)
        return finder.functions
    }

    /// Every closure in `file`, in the order of the file.
    private static func closures(in file: SourceFileSyntax) -> [ClosureExprSyntax] {
        let finder = ClosureFinder(viewMode: .sourceAccurate)
        finder.walk(file)
        return finder.closures
    }

    /// The accessors of every property and subscript in `file`, in the order of the file.
    private static func accessors(in file: SourceFileSyntax) -> [AccessorBlockSyntax] {
        let finder = AccessorFinder(viewMode: .sourceAccurate)
        finder.walk(file)
        return finder.accessors
    }

    /// The name of the property `accessor` belongs to, or `subscript` for a subscript's.
    private static func name(of accessor: AccessorBlockSyntax) throws -> String {
        if accessor.parent?.is(SubscriptDeclSyntax.self) == true { return "subscript" }
        if let pattern = accessor.parent?.as(PatternBindingSyntax.self)?.pattern.as(IdentifierPatternSyntax.self) {
            return pattern.identifier.text
        }
        throw StepFailure("Some accessors belong to no named property or subscript: \(accessor)")
    }

    /// The name of the innermost constant whose value `closure` is in: `sorted`, for `let sorted = items.sorted { … }`.
    private static func name(of closure: ClosureExprSyntax) throws -> String {
        var ancestor = closure.parent
        while let node = ancestor {
            if let pattern = node.as(PatternBindingSyntax.self)?.pattern.as(IdentifierPatternSyntax.self) {
                return pattern.identifier.text
            }
            ancestor = node.parent
        }
        throw StepFailure("A closure isn't in the value of a constant, so the table has no name for it: \(closure)")
    }
}
