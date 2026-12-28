import Gherkin

/// The steps of `clock-determinism.feature`.
extension EffectSteps {
    /// The columns `Then the clock reads are:` can have after the one that names each row.
    enum ClockColumn: String, CaseIterable {
        case reads
        case line
        case contradictsItsClaim = "contradicts its claim"

        /// The columns that can describe `subject`: only a function's claim can be checked.
        static func columns(for subject: EffectWorld.ClockSubject) -> [Self] {
            subject == .function ? allCases : [.reads, .line]
        }

        /// This part of `answer`. Where no clock read was found, there is no name and no line.
        func value(in answer: EffectWorld.ClockAnswer) -> String {
            switch self {
            case .reads: answer.marker ?? ""
            case .line: answer.line.map(String.init) ?? ""
            case .contradictsItsClaim: answer.contradictsClaim ? "yes" : "no"
            }
        }
    }

    static func defineClockSteps(in registry: inout StepRegistry<EffectWorld>) throws {
        try registry.define("clock reads are looked for in every function") { world, _ in
            try world.findClockReadsInFunctions()
        }
        try registry.define("clock reads are looked for in every variable") { world, _ in
            try world.findClockReadsInVariables()
        }
        try registry.define("clock reads are looked for in every closure") { world, _ in
            try world.findClockReadsInClosures()
        }
        try registry.define("the clock reads are:") { world, context in
            let found = try world.requireClockReads()
            try checkClockReads(found.answers, in: found.subject, against: context.dataTable())
        }
    }

    /// What was found in each function, variable or closure, in the table's columns, one row for each in the order of
    /// the file.
    private static func checkClockReads(
        _ answers: [EffectWorld.ClockAnswer],
        in subject: EffectWorld.ClockSubject,
        against table: DataTable
    ) throws {
        let header = table.header ?? []
        try expect(
            header.first == subject.rawValue,
            "The table's first column is \"\(subject.rawValue)\", which names each row's \(subject.rawValue)."
        )
        let allowed = ClockColumn.columns(for: subject)
        let columns = try header.dropFirst().map { name in
            guard let column = ClockColumn(rawValue: name), allowed.contains(column) else {
                let known = allowed.map(\.rawValue).joined(separator: ", ")
                throw StepFailure("The table has a column \"\(name)\". After the first, its columns can be \(known).")
            }
            return column
        }
        let actual = answers.map { answer in [answer.name] + columns.map { $0.value(in: answer) } }
        try expectEqual(rows: actual, Array(table.rows.dropFirst()), what: "The clock reads", header: header)
    }
}
