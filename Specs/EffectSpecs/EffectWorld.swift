import Gherkin
import SwiftEffectInference
import SwiftParser
import SwiftSyntax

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

    /// The file `Given the Swift file:` wrote, parsed.
    private(set) var file: SourceFileSyntax?
    /// The files `And another Swift file:` added, parsed.
    private(set) var otherFiles: [SourceFileSyntax] = []
    /// What a When step about construction facts built, from the first file or from every file. It is nil when none has
    /// run.
    private(set) var constructionFacts: ConstructionFacts?
    /// What the `When` step found, one answer for each function, closure or property, in the order of the
    /// files.
    private(set) var purity: (subject: Subject, answers: [PurityAnswer])?

    /// The attributes `Given the attributes that declare an effect are:` lists, or the library's own.
    var recognition = EffectAnnotationParser.AttributeRecognition.default
    /// What `When the annotations are read` found, one answer for each function and variable, in the order of the file.
    private(set) var declared: [DeclaredAnswer]?
    /// What `When the doc comments are read` found, one answer for each function and variable, in the order of the
    /// file.
    var docComments: [DocComment]?

    /// The frameworks `Given only the rules for {string} are turned on` names, or nil for all of them.
    var enabledFrameworks: Set<String>?
    /// What `When the effect of every call is inferred` found, one answer for each call, in the order of the file.
    private(set) var calls: [CallAnswer]?

    /// What a `When` step about bodies found, one answer for each function and each closure a `let` or `var` holds, in
    /// the order of the files.
    var bodies: [BodyAnswer]?
    /// The table that `When the symbol table is built` or a step about bodies made.
    var table: EffectSymbolTable?

    /// What `When captured writes are looked for in every closure` found, one answer for each, in the order of the
    /// file.
    var capturedWrites: [CapturedWrite]?
    /// What `When clock reads are looked for in every function` found, or the same step for variables or closures, one
    /// answer for each, in the order of the file.
    var clockReads: (subject: ClockSubject, answers: [ClockAnswer])?

    /// What `When sources of nondeterminism are looked for in every function` found, one answer for each, in the order
    /// of the file.
    var sources: [SourceAnswer]?
    /// What `When every closure is checked for running on its own` found, one answer for each, in the order of the
    /// file.
    var ownClosures: [OwnClosure]?

    /// `Given the Swift file:`. Code that doesn't parse fails the step: the parser would repair it, and the library
    /// would judge the repaired code, not the code the scenario shows.
    func write(_ text: String) throws {
        file = try Self.parse(text)
    }

    /// `And another Swift file:`, which only the steps about bodies, the symbol table and every file read.
    func writeAnother(_ text: String) throws {
        _ = try requireFile()
        otherFiles.append(try Self.parse(text))
    }

    /// `When construction facts are built from the file`: the file stands for all of a package's sources.
    func buildConstructionFacts() throws {
        constructionFacts = ConstructionFacts.build(from: [try requireFile()])
    }

    /// `When construction facts are built from every file`: the files are all of a package's sources.
    func buildConstructionFactsFromEveryFile() throws {
        constructionFacts = ConstructionFacts.build(from: try requireFiles())
    }

    /// `When the purity of every function is inferred`: a `PurityInferrer` asks about each function the file
    /// declares, nested ones and protocol requirements included. It has the construction facts, if they were built.
    func inferPurity() throws {
        inferPurity(in: [try requireFile()])
    }

    /// `When the purity of every function in every file is inferred`: one `PurityInferrer` for all of them.
    func inferPurityInEveryFile() throws {
        inferPurity(in: try requireFiles())
    }

    private func inferPurity(in files: [SourceFileSyntax]) {
        let inferrer = PurityInferrer(constructionFacts: constructionFacts ?? .empty)
        let answers = files.flatMap(Self.functions(in:)).map { function in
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
        let finder = SyntaxFinder.Annotated(viewMode: .sourceAccurate)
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
            guard let variable = declaration.as(VariableDeclSyntax.self) else {
                throw StepFailure("A declaration is neither a function nor a variable: \(declaration)")
            }
            return DeclaredAnswer(
                name: try Self.name(of: variable),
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
        let finder = SyntaxFinder.Calls(viewMode: .sourceAccurate)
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

    func requireFile() throws -> SourceFileSyntax {
        guard let file else {
            throw StepFailure("No Swift file yet: a scenario starts with \"Given the Swift file:\".")
        }
        return file
    }

    func requireConstructionFacts() throws -> ConstructionFacts {
        guard let constructionFacts else {
            throw StepFailure("No construction facts yet: a When step that builds them comes first.")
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

    /// Every function `file` declares, in the order of the file.
    static func functions(in file: SourceFileSyntax) -> [FunctionDeclSyntax] {
        let finder = SyntaxFinder.Functions(viewMode: .sourceAccurate)
        finder.walk(file)
        return finder.functions
    }

    /// Every closure in `file`, in the order of the file.
    static func closures(in file: SourceFileSyntax) -> [ClosureExprSyntax] {
        let finder = SyntaxFinder.Closures(viewMode: .sourceAccurate)
        finder.walk(file)
        return finder.closures
    }

    /// The accessors of every property and subscript in `file`, in the order of the file.
    private static func accessors(in file: SourceFileSyntax) -> [AccessorBlockSyntax] {
        let finder = SyntaxFinder.Accessors(viewMode: .sourceAccurate)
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

    /// The name of `variable`, or of the first when it declares several.
    static func name(of variable: VariableDeclSyntax) throws -> String {
        guard let pattern = variable.bindings.first?.pattern.as(IdentifierPatternSyntax.self) else {
            throw StepFailure("A variable has no name for the table: \(variable)")
        }
        return pattern.identifier.text
    }

    /// The name of the innermost constant whose value `closure` is in: `sorted`, for `let sorted = items.sorted { … }`.
    static func name(of closure: ClosureExprSyntax) throws -> String {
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
