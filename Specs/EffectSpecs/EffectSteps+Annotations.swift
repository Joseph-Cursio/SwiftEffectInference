import Gherkin
import SwiftEffectInference

/// The steps of the features in `annotations/`.
extension EffectSteps {
    /// The columns `Then the annotations say:` can have, each a question `EffectAnnotationParser` answers.
    enum AnnotationColumn: String, CaseIterable {
        case declaration
        case effect
        case unknown
        case clockDeterministic = "clock-deterministic"

        /// This part of `answer`.
        func value(in answer: EffectWorld.DeclaredAnswer) -> String {
            switch self {
            case .declaration: answer.name
            case .effect: answer.effect.map(EffectSteps.name(of:)) ?? "none"
            case .unknown: answer.isUnknown ? "yes" : "no"
            case .clockDeterministic: answer.isClockDeterministic ? "yes" : "no"
            }
        }
    }

    static func defineAnnotationSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("the attributes that declare an effect are:") { world, context in
            world.recognition = try recognition(from: context.dataTable())
        }
        try registry.define("the annotations are read") { world, _ in
            try world.readAnnotations()
        }
        try registry.define("the annotations say:") { world, context in
            try checkAnnotations(world.requireDeclared(), against: context.dataTable())
        }
    }

    /// The attribute names a table lists, each with its effect. Without a row for `pure`, the library's default for it
    /// stays, as it does for a caller that leaves that argument out.
    private static func recognition(from table: DataTable) throws -> EffectAnnotationParser.AttributeRecognition {
        try expect(
            table.header == ["attribute", "effect"],
            "The table's columns are \"attribute\" and \"effect\"."
        )
        var names: [Effect: Set<String>] = [:]
        for row in table.rows.dropFirst() {
            let effects = try effects(in: row[1])
            guard let effect = effects.first, effects.count == 1 else {
                throw StepFailure("\"\(row[0])\" needs one effect.")
            }
            if case .externallyIdempotent(keyParameter: .some) = effect {
                throw StepFailure("\"\(row[0])\" can't name a key: each use of the attribute names its own.")
            }
            names[effect, default: []].insert(row[0])
        }
        let idempotent = names[.idempotent] ?? []
        let nonIdempotent = names[.nonIdempotent] ?? []
        let observational = names[.observational] ?? []
        let external = names[.externallyIdempotent(keyParameter: nil)] ?? []
        guard let pure = names[.pure] else {
            return .init(
                idempotent: idempotent,
                nonIdempotent: nonIdempotent,
                observational: observational,
                externallyIdempotent: external
            )
        }
        return .init(
            idempotent: idempotent,
            nonIdempotent: nonIdempotent,
            observational: observational,
            externallyIdempotent: external,
            pure: pure
        )
    }

    /// What each function and variable says, in the table's columns, one row for each in the order of the file.
    private static func checkAnnotations(_ answers: [EffectWorld.DeclaredAnswer], against table: DataTable) throws {
        let header = table.header ?? []
        let columns = try header.map { name in
            guard let column = AnnotationColumn(rawValue: name) else {
                let known = AnnotationColumn.allCases.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". Its columns can be \(known).")
            }
            return column
        }
        try expect(columns.first == .declaration, "The table's first column is \"declaration\".")
        let actual = answers.map { answer in columns.map { $0.value(in: answer) } }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The annotations", header: header)
    }
}
