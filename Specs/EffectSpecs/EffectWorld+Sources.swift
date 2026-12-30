import Gherkin
import SwiftEffectInference
import SwiftSyntax

/// What a scenario asks `NondeterminismSources` and `EscapingClosurePolicy`.
extension EffectWorld {
    /// The first source of nondeterminism in one function.
    struct SourceAnswer {
        let name: String
        /// `source(of:)` of the first call or member that is one, or nil when none is.
        let source: NondeterminismSource?
        /// The line the source starts on.
        let line: Int?
    }

    /// What `EscapingClosurePolicy` says about one closure.
    struct OwnClosure {
        /// The name of the constant the closure helps define.
        let name: String
        /// `isEscaping(_:)`.
        let isOnItsOwn: Bool
    }

    /// `When sources of nondeterminism are looked for in every function`: `NondeterminismSources` is asked about each
    /// call, and each member that isn't called, in the function's body.
    func findSources() throws {
        let file = try requireFile()
        let converter = SourceLocationConverter(fileName: "File.swift", tree: file)
        sources = Self.functions(in: file).map { function in
            let finder = SyntaxFinder.Sources(viewMode: .sourceAccurate)
            if let body = function.body { finder.walk(body) }
            return SourceAnswer(
                name: function.name.text,
                source: finder.first,
                line: finder.first.map { converter.location(for: $0.position).line }
            )
        }
    }

    /// `When every closure is checked for running on its own`: nested ones included.
    func checkClosures() throws {
        ownClosures = try Self.closures(in: requireFile()).map { closure in
            OwnClosure(name: try Self.name(of: closure), isOnItsOwn: EscapingClosurePolicy.isEscaping(closure))
        }
    }

    func requireSources() throws -> [SourceAnswer] {
        guard let sources else {
            throw StepFailure("No sources were looked for yet: a When step comes before this.")
        }
        return sources
    }

    func requireOwnClosures() throws -> [OwnClosure] {
        guard let ownClosures else {
            throw StepFailure("No closures were checked yet: a When step comes before this.")
        }
        return ownClosures
    }
}
