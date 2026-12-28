/// The cases about clock reads, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let clockReads = "the clock reads are:"
    private static let code = given("""
        @ClockDeterministic func stamp() -> Date {
            Date()
        }
        func later(_ date: Date) -> Date { date + 60 }
        let ages = dates.map { $0.distance(to: Date.now) }
        """)

    static let failingForClocks: [Case] = [
        clockCase("a clock read left out", "function", """
            | function | reads |
            | stamp    |       |
            | later    |       |
            """, "+ | stamp    | Date() |"),
        clockCase("a clock read that isn't there", "function", """
            | function | reads  |
            | stamp    | Date() |
            | later    | Date() |
            """, "the rows differ"),
        clockCase("a function without a clock read left out", "function", """
            | function | reads  |
            | stamp    | Date() |
            """, "the feature has 1 row, and the result has 2 rows"),
        clockCase("a clock read on the wrong line", "function", """
            | function | line |
            | stamp    | 1    |
            | later    |      |
            """, "+ | stamp    | 2    |"),
        clockCase("a contradiction missed", "function", """
            | function | contradicts its claim |
            | stamp    | no                    |
            | later    | no                    |
            """, "+ | stamp    | yes"),
        clockCase("a variable's clock read left out", "variable", """
            | variable | reads |
            | ages     |       |
            """, "+ | ages     | Date.now |"),
        clockCase("a closure's clock read left out", "closure", """
            | closure | reads |
            | ages    |       |
            """, "+ | ages    | Date.now |"),
        clockCase("a claim asked about for a variable", "variable", """
            | variable | contradicts its claim |
            | ages     | no                    |
            """, "After the first, its columns can be reads, line."),
        clockCase("variables in a table of functions", "function", """
            | variable | reads    |
            | ages     | Date.now |
            """, "The table's first column is \"function\""),
        Case(
            testDescription: "clock reads asked for before they were looked for",
            steps: code + "    Then \(clockReads)\n      | function |\n",
            failingStep: clockReads,
            message: "No clock reads were looked for yet"
        ),
    ]

    static let passingForClocks: [Case] = [
        clockCase("every column, for functions", "function", """
            | function | reads  | line | contradicts its claim |
            | stamp    | Date() | 2    | yes                   |
            | later    |        |      | no                    |
            """, ""),
    ]

    /// A scenario that looks for clock reads in every `subject` of `code` and compares them with `table`.
    private static func clockCase(_ name: String, _ subject: String, _ table: String, _ message: String) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let when = "    When clock reads are looked for in every \(subject)"
        return Case(
            testDescription: name,
            steps: code + ([when, "    Then " + clockReads] + rows + [""]).joined(separator: "\n"),
            failingStep: clockReads,
            message: message
        )
    }
}
