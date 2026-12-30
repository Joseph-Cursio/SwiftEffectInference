import Gherkin
import SwiftEffectInference

/// The steps the features in Specs/Features use, exactly those Specs/STEPS.md lists. A new phrase goes in both.
enum EffectSteps {
    /// The columns `Then the verdicts are:` can have, each a part of what `PurityInferrer` says about a function,
    /// closure or property.
    enum VerdictColumn: String, CaseIterable {
        case function
        case closure
        case property
        case verdict
        case reason
        case wholeDomainReason = "whole-domain reason"

        /// The columns that can describe `subject`, the one that names it first.
        static func columns(for subject: EffectWorld.Subject) -> [Self] {
            switch subject {
            case .function: [.function, .verdict, .reason, .wholeDomainReason]
            case .closure: [.closure, .verdict, .reason]
            case .property: [.property, .verdict, .reason]
            }
        }

        /// This part of `answer`. One that wasn't refuted has an empty reason.
        func value(in answer: EffectWorld.PurityAnswer) -> String {
            switch self {
            case .function, .closure, .property: answer.name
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
        try registry.define("construction facts are built from the file") { world, _ in
            try world.buildConstructionFacts()
        }
        try registry.define("the purity of every function is inferred") { world, _ in
            try world.inferPurity()
        }
        try registry.define("the purity of every closure is inferred") { world, _ in
            try world.inferClosurePurity()
        }
        try registry.define("the purity of every property with accessors is inferred") { world, _ in
            try world.inferPropertyPurity()
        }
        try registry.define("the verdicts are:") { world, context in
            let purity = try world.requirePurity()
            try checkVerdicts(of: purity.answers, for: purity.subject, against: context.dataTable())
        }
        try registry.define("constructing these types is refuted:") { world, context in
            try checkRefutedTypes(in: world.requireConstructionFacts(), against: context.dataTable())
        }
        try defineLatticeSteps(in: &registry)
        try defineAnnotationSteps(in: &registry)
        try defineScanningSteps(in: &registry)
        try defineCapturedWriteSteps(in: &registry)
        try defineClockSteps(in: &registry)
        try defineCallSiteSteps(in: &registry)
        try defineBodySteps(in: &registry)
        try defineSymbolTableSteps(in: &registry)
        try definePackageSteps(in: &registry)
        try defineSourceSteps(in: &registry)
        return registry
    }

    /// Every type the facts refute, by its qualified name in alphabetical order, with the reason a consumer would
    /// report at the type.
    private static func checkRefutedTypes(in facts: ConstructionFacts, against table: DataTable) throws {
        let header = table.header ?? []
        try expect(header == ["type", "reason"], "The table's columns are \"type\" and \"reason\".")
        let actual = facts.refutedTypeNames.map { [$0, facts.refutation(constructing: $0)?.description ?? ""] }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The refuted types", header: header)
    }

    /// Each function's, closure's or property's verdict and reasons, in the table's columns, one row for each in the
    /// order of the file.
    private static func checkVerdicts(
        of answers: [EffectWorld.PurityAnswer],
        for subject: EffectWorld.Subject,
        against table: DataTable
    ) throws {
        let header = table.header ?? []
        let allowed = VerdictColumn.columns(for: subject)
        var columns: [VerdictColumn] = []
        for name in header {
            guard let column = VerdictColumn(rawValue: name), allowed.contains(column) else {
                let known = allowed.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". Its columns can be \(known).")
            }
            columns.append(column)
        }
        try expect(
            columns.first == allowed.first,
            "The table's first column is \"\(subject.rawValue)\", which names each row's \(subject.rawValue)."
        )
        let actual = answers.map { answer in columns.map { $0.value(in: answer) } }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The verdicts", header: header)
    }
}
