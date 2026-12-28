/// The cases about captured writes, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let capturedWrites = "the captured writes are:"
    private static let code = given("let summed = { total += $0 }\nlet read = { limit - $0 }")

    static let failingForCapturedWrites: [Case] = [
        writeCase("a captured write left out", """
            | closure | writes to |
            | summed  |           |
            | read    |           |
            """, "+ | summed  | total     |"),
        writeCase("a captured write that isn't there", """
            | closure | writes to |
            | summed  | total     |
            | read    | limit     |
            """, "the rows differ"),
        writeCase("a closure without a captured write left out", """
            | closure | writes to |
            | summed  | total     |
            """, "the feature has 1 row, and the result has 2 rows"),
        writeCase("a column of captured writes the step doesn't know", """
            | closure | verdict |
            | summed  | refuted |
            """, "The table's columns are \"closure\" and \"writes to\"."),
        Case(
            testDescription: "captured writes asked for before they were looked for",
            steps: code + "    Then \(capturedWrites)\n      | closure | writes to |\n",
            failingStep: capturedWrites,
            message: "No captured writes were looked for yet"
        ),
    ]

    static let passingForCapturedWrites: [Case] = [
        writeCase("a closure that writes to a capture, and one that doesn't", """
            | closure | writes to |
            | summed  | total     |
            | read    |           |
            """, ""),
    ]

    /// A scenario that looks for the captured writes in `code` and compares them with `table`.
    private static func writeCase(_ name: String, _ table: String, _ message: String) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = ["    When captured writes are looked for in every closure", "    Then " + capturedWrites]
        return Case(
            testDescription: name,
            steps: code + (steps + rows + [""]).joined(separator: "\n"),
            failingStep: capturedWrites,
            message: message
        )
    }
}
