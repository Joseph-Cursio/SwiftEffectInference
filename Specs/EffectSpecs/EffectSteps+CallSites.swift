import Gherkin
import SwiftEffectInference

/// The steps of the features in `call-sites/`.
extension EffectSteps {
    /// The columns `Then the calls are:` can have.
    enum CallColumn: String, CaseIterable {
        case call
        case effect
        case reason

        /// This part of `answer`. A call no rule applies to has the effect `none` and an empty reason.
        func value(in answer: EffectWorld.CallAnswer) -> String {
            switch self {
            case .call: answer.name
            case .effect: answer.effect.map(EffectSteps.name(of:)) ?? "none"
            case .reason: answer.reason ?? ""
            }
        }
    }

    static func defineCallSiteSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("only the rules for {string} are turned on") { world, context in
            guard case let .string(list) = context.arguments.first else {
                throw StepFailure("The step needs the frameworks' names in quotes.")
            }
            let names = list.split(separator: ",").map { String($0.drop { $0 == " " }) }
            let unknown = names.filter { !FrameworkGates.knownFrameworks.contains($0) }
            try expect(unknown.isEmpty, "The library has no rules for \(unknown.joined(separator: ", ")).")
            world.enabledFrameworks = Set(names)
        }
        try registry.define("the effect of every call is inferred") { world, _ in
            try world.inferCalls()
        }
        try registry.define("the calls are:") { world, context in
            try checkCalls(world.requireCalls(), against: context.dataTable())
        }
    }

    /// What each call's effect is taken to be, in the table's columns, one row for each call in the order of the file.
    private static func checkCalls(_ answers: [EffectWorld.CallAnswer], against table: DataTable) throws {
        let header = table.header ?? []
        let columns = try header.map { name in
            guard let column = CallColumn(rawValue: name) else {
                let known = CallColumn.allCases.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". Its columns can be \(known).")
            }
            return column
        }
        try expect(columns.first == .call, "The table's first column is \"call\".")
        let actual = answers.map { answer in columns.map { $0.value(in: answer) } }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The calls", header: header)
    }
}
