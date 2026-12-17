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

/// What one scenario has set up and found. Each scenario gets its own, and nothing in it is shared, so scenarios can
/// run in parallel.
final class EffectWorld {
    /// What a scenario asked about.
    enum Subject: String {
        case function
        case closure
    }

    /// What `PurityInferrer` says about one function or closure.
    struct PurityAnswer {
        /// The function's name, as declared, or that of the constant the closure helps define.
        let name: String
        /// A closure's is `.pure` or `.refuted`, never `.pureButPartial`.
        let verdict: PurityVerdict
        /// `refutation(for:)`: why the verdict is `.refuted`, or nil when it isn't.
        let refutation: PurityRefutation?
        /// `wholeDomainRefutation(for:)`: why the function isn't pure over its whole domain, or nil when it is. The
        /// library doesn't ask this about a closure, so it is nil for one.
        let wholeDomainRefutation: PurityRefutation?
    }

    /// The file `Given the Swift file:` wrote, parsed.
    private(set) var file: SourceFileSyntax?
    /// What the `When` step found, one answer for each function or closure, in the order of the file.
    private(set) var purity: (subject: Subject, answers: [PurityAnswer])?

    /// `Given the Swift file:`. Code that doesn't parse fails the step: the parser would repair it, and the library
    /// would judge the repaired code, not the code the scenario shows.
    func write(_ text: String) throws {
        let parsed = Parser.parse(source: text)
        guard !parsed.hasError else {
            throw StepFailure("The Swift file doesn't parse, so the library would read a repaired version of it.")
        }
        file = parsed
    }

    /// `When the purity of every function is inferred`: a `PurityInferrer` with no construction facts asks about each
    /// function the file declares, nested ones and protocol requirements included.
    func inferPurity() throws {
        let inferrer = PurityInferrer()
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

    /// `When the purity of every closure is inferred`: a `PurityInferrer` with no construction facts asks about each
    /// closure in the file, nested ones included.
    func inferClosurePurity() throws {
        let inferrer = PurityInferrer()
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

    func requireFile() throws -> SourceFileSyntax {
        guard let file else {
            throw StepFailure("No Swift file yet: a scenario starts with \"Given the Swift file:\".")
        }
        return file
    }

    func requirePurity() throws -> (subject: Subject, answers: [PurityAnswer]) {
        guard let purity else {
            throw StepFailure("Nothing was inferred yet: a When step comes before this.")
        }
        return purity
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
