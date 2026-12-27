/// The cases about functions' bodies, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let bodies = "the bodies give:"
    private static let once = "the effect of every function is inferred from its body"
    private static let following = "effects are followed from function to function"
    private static let code = given("""
        /// @lint.effect non_idempotent
        func charge() {}
        func pay() { charge() }
        func buy() { pay() }
        let count = 1
        """)

    static let failingForBodies: [Case] = [
        bodyCase("a function left out", once, """
            | function | effect        |
            | pay      | nonIdempotent |
            """, "the feature has 1 row, and the result has 3 rows"),
        bodyCase("a wrong effect for a body", once, """
            | function | effect        |
            | charge   | none          |
            | pay      | idempotent    |
            | buy      | none          |
            """, "+ | pay      | nonIdempotent |"),
        bodyCase("an effect followed too far", once, """
            | function | effect        |
            | charge   | none          |
            | pay      | nonIdempotent |
            | buy      | nonIdempotent |
            """, "+ | buy      | none          |"),
        bodyCase("a wrong depth", following, """
            | function | depth |
            | charge   |       |
            | pay      | 1     |
            | buy      | 1     |
            """, "+ | buy      | 2     |"),
        bodyCase("a depth over the limit", following + ", at most 1 times", """
            | function | depth |
            | charge   |       |
            | pay      | 1     |
            | buy      | 2     |
            """, "+ | buy      | 1     |"),
        bodyCase("a declaration taken for a guess", once, """
            | function | rests on     |
            | charge   |              |
            | pay      | a guess      |
            | buy      |              |
            """, "+ | pay      | declarations |"),
        bodyCase("a column of bodies the step doesn't know", once, """
            | function | verdict |
            | pay      | pure    |
            """, "Its columns can be function, effect, depth, rests on."),
        bodyCase("a table that doesn't name the functions first", once, """
            | effect        | function |
            | nonIdempotent | pay      |
            """, "The table's first column is \"function\"."),
        Case(
            testDescription: "bodies asked for before they were looked at",
            steps: code + "    Then \(bodies)\n      | function |\n",
            failingStep: bodies,
            message: "No bodies were looked at yet"
        ),
        Case(
            testDescription: "another file before the first",
            steps: another("func stop() {}"),
            failingStep: "another Swift file:",
            message: "No Swift file yet"
        ),
        Case(
            testDescription: "another file that doesn't parse",
            steps: code + another("func stop( {}"),
            failingStep: "another Swift file:",
            message: "The Swift file doesn't parse"
        ),
    ]

    static let passingForBodies: [Case] = [
        bodyCase("everything about each function, in the order of the files", following, """
            | function | effect        | depth | rests on     |
            | charge   | none          |       |              |
            | pay      | nonIdempotent | 1     | declarations |
            | buy      | nonIdempotent | 2     | declarations |
            | stop     | nonIdempotent | 1     | a guess      |
            """, "", files: code + another("let stop: () -> Void = { send() }")),
    ]

    private static func another(_ code: String) -> String {
        given(code).replacing("Given the Swift file:", with: "And another Swift file:")
    }

    /// A scenario that works out the effects in `files` with the step `when`, and compares them with `table`.
    private static func bodyCase(
        _ name: String, _ when: String, _ table: String, _ message: String, files: String = code
    ) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = ["    When " + when, "    Then " + bodies] + rows + [""]
        return Case(
            testDescription: name,
            steps: files + steps.joined(separator: "\n"),
            failingStep: bodies,
            message: message
        )
    }
}
