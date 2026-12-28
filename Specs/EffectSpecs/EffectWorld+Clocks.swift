import Gherkin
import SwiftEffectInference
import SwiftSyntax

/// What a scenario finds about the clocks its code reads.
extension EffectWorld {
    /// What a scenario looked for clock reads in.
    enum ClockSubject: String {
        case function
        case variable
        case closure
    }

    /// What `ClockDeterminismRefuter` says about one function, variable or closure.
    struct ClockAnswer {
        /// The function's or variable's name, or that of the constant the closure helps define.
        let name: String
        /// `refutation(for:)`'s marker, or nil when it has no opinion.
        let marker: String?
        /// The line the marker is on.
        let line: Int?
        /// Whether `contradictedClaim(in:)` finds something. The library asks this only about a function, so it is
        /// false for the others.
        let contradictsClaim: Bool
    }

    /// `When clock reads are looked for in every function`.
    func findClockReadsInFunctions() throws {
        let file = try requireFile()
        let refuter = ClockDeterminismRefuter()
        let finder = SyntaxFinder.Functions(viewMode: .sourceAccurate)
        finder.walk(file)
        let answers = finder.functions.map { function in
            answer(
                for: function.name.text,
                refuter.refutation(for: function),
                in: file,
                contradictsClaim: refuter.contradictedClaim(in: function) != nil
            )
        }
        clockReads = (.function, answers)
    }

    /// `When clock reads are looked for in every variable`: each `let` or `var`, local ones included.
    func findClockReadsInVariables() throws {
        let file = try requireFile()
        let finder = SyntaxFinder.Annotated(viewMode: .sourceAccurate)
        finder.walk(file)
        let answers = try finder.declarations.compactMap { $0.as(VariableDeclSyntax.self) }.map { variable in
            answer(
                for: try Self.name(of: variable), ClockDeterminismRefuter().refutation(for: variable), in: file
            )
        }
        clockReads = (.variable, answers)
    }

    /// `When clock reads are looked for in every closure`: nested ones included.
    func findClockReadsInClosures() throws {
        let file = try requireFile()
        let answers = try Self.closures(in: file).map { closure in
            answer(for: try Self.name(of: closure), ClockDeterminismRefuter().refutation(for: closure), in: file)
        }
        clockReads = (.closure, answers)
    }

    func requireClockReads() throws -> (subject: ClockSubject, answers: [ClockAnswer]) {
        guard let clockReads else {
            throw StepFailure("No clock reads were looked for yet: a When step comes before this.")
        }
        return clockReads
    }

    private func answer(
        for name: String,
        _ witness: AmbientTimeWitness?,
        in file: SourceFileSyntax,
        contradictsClaim: Bool = false
    ) -> ClockAnswer {
        let converter = SourceLocationConverter(fileName: "File.swift", tree: file)
        return ClockAnswer(
            name: name,
            marker: witness?.marker,
            line: witness.map { converter.location(for: $0.position).line },
            contradictsClaim: contradictsClaim
        )
    }
}
