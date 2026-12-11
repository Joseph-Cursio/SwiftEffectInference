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

/// What one scenario has set up and found. Each scenario gets its own, and nothing in it is shared, so scenarios can
/// run in parallel.
final class EffectWorld {
    /// What `PurityInferrer` says about one function.
    struct PurityAnswer {
        /// The function's name, as declared.
        let name: String
        let verdict: PurityVerdict
        /// `refutation(for:)`: why the verdict is `.refuted`, or nil when it isn't.
        let refutation: PurityRefutation?
        /// `wholeDomainRefutation(for:)`: why the function isn't pure over its whole domain, or nil when it is.
        let wholeDomainRefutation: PurityRefutation?
    }

    /// The file `Given the Swift file:` wrote, parsed.
    private(set) var file: SourceFileSyntax?
    /// What the `When` step found, one answer for each function, in the order of the file.
    private(set) var purity: [PurityAnswer]?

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
        purity = try Self.functions(in: requireFile()).map { function in
            PurityAnswer(
                name: function.name.text,
                verdict: inferrer.verdict(for: function),
                refutation: inferrer.refutation(for: function),
                wholeDomainRefutation: inferrer.wholeDomainRefutation(for: function)
            )
        }
    }

    func requireFile() throws -> SourceFileSyntax {
        guard let file else {
            throw StepFailure("No Swift file yet: a scenario starts with \"Given the Swift file:\".")
        }
        return file
    }

    func requirePurity() throws -> [PurityAnswer] {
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
}
