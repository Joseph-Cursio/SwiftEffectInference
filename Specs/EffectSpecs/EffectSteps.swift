import Gherkin
import SwiftEffectInference

/// The steps the features in Specs/Features use, exactly those Specs/STEPS.md lists. A new phrase goes in both.
enum EffectSteps {
    /// The columns `Then the verdicts are:` can have, each a part of what `PurityInferrer` says about a function.
    enum VerdictColumn: String, CaseIterable {
        case function
        case verdict
        case reason
        case wholeDomainReason = "whole-domain reason"

        /// This part of `answer`. A function that wasn't refuted has an empty reason.
        func value(in answer: EffectWorld.PurityAnswer) -> String {
            switch self {
            case .function: answer.name
            case .verdict: Self.words(for: answer.verdict)
            case .reason: answer.refutation?.description ?? ""
            case .wholeDomainReason: answer.wholeDomainRefutation?.description ?? ""
            }
        }

        /// A verdict as a feature writes it.
        static func words(for verdict: PurityVerdict) -> String {
            switch verdict {
            case .pure: "pure"
            case .pureButPartial: "pure but partial"
            case .refuted: "refuted"
            }
        }
    }

    static func registry() throws -> StepRegistry<EffectWorld> {
        var registry = StepRegistry<EffectWorld>()
        try registry.define("the Swift file:") { world, context in
            try world.write(context.docString().content)
        }
        try registry.define("the purity of every function is inferred") { world, _ in
            try world.inferPurity()
        }
        try registry.define("the verdicts are:") { world, context in
            try checkVerdicts(of: world.requirePurity(), against: context.dataTable())
        }
        return registry
    }

    /// Each function's verdict and reasons, in the table's columns, one row for each function in the order of the file.
    private static func checkVerdicts(of answers: [EffectWorld.PurityAnswer], against table: DataTable) throws {
        let header = table.header ?? []
        var columns: [VerdictColumn] = []
        for name in header {
            guard let column = VerdictColumn(rawValue: name) else {
                let known = VerdictColumn.allCases.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". Its columns can be \(known).")
            }
            columns.append(column)
        }
        try expect(
            columns.first == .function,
            "The table's first column is \"function\", which names each row's function."
        )
        let actual = answers.map { answer in columns.map { $0.value(in: answer) } }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The verdicts", header: header)
    }
}
