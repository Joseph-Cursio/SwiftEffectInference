import Gherkin
import SwiftEffectInference

/// The steps of the features in `bodies/`.
extension EffectSteps {
    /// The columns `Then the bodies give:` can have.
    enum BodyColumn: String, CaseIterable {
        case function
        case effect
        case depth
        case restsOn = "rests on"

        /// This part of `answer`. A function nothing was worked out for has the effect `none`, and the rest empty.
        func value(in answer: EffectWorld.BodyAnswer) -> String {
            switch self {
            case .function: answer.name
            case .effect: (answer.inference?.effect).map(EffectSteps.name(of:)) ?? "none"
            case .depth: (answer.inference?.depth).map(String.init) ?? ""
            case .restsOn: Self.name(of: answer.inference?.anchor)
            }
        }

        private static func name(of anchor: BodyInference.Anchor?) -> String {
            switch anchor {
            case .declared: "declarations"
            case .heuristic: "a guess"
            case nil: ""
            }
        }
    }

    static func defineBodySteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("another Swift file:") { world, context in
            try world.writeAnother(context.docString().content)
        }
        try registry.define("the effect of every function is inferred from its body") { world, _ in
            try world.inferBodies(following: false)
        }
        try registry.define("effects are followed from function to function") { world, _ in
            try world.inferBodies(following: true)
        }
        try registry.define("effects are followed from function to function, at most {int} times") { world, context in
            guard case let .int(limit) = context.arguments.first else {
                throw StepFailure("The step needs a number of times.")
            }
            try world.inferBodies(following: true, maxHops: limit)
        }
        try registry.define("the bodies give:") { world, context in
            try checkBodies(world.requireBodies(), against: context.dataTable())
        }
    }

    /// What each function's body gives, in the table's columns, one row for each in the order of the files.
    private static func checkBodies(_ answers: [EffectWorld.BodyAnswer], against table: DataTable) throws {
        let header = table.header ?? []
        let columns = try header.map { name in
            guard let column = BodyColumn(rawValue: name) else {
                let known = BodyColumn.allCases.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". Its columns can be \(known).")
            }
            return column
        }
        try expect(columns.first == .function, "The table's first column is \"function\".")
        let actual = answers.map { answer in columns.map { $0.value(in: answer) } }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The bodies", header: header)
    }
}
