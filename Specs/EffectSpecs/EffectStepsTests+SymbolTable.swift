/// The cases about the symbol table, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let build = "the symbol table is built"
    private static let symbols = "the symbol table has:"
    private static let lookups = "the calls find:"
    private static let code = given("""
        /// @lint.effect non_idempotent
        func charge(amount: Int, later: Bool = false) {}
        func pay() { charge(amount: 1) }
        func order() { pay() }
        """)

    static let failingForSymbolTable: [Case] = [
        symbolCase("a signature the table doesn't have", symbols, """
            | signature             | effect        |
            | charge(amount:later:) | nonIdempotent |
            | pay()                 | nonIdempotent |
            """, "the feature has 2 rows, and the result has 1 row"),
        symbolCase("a wrong effect in the table", symbols, """
            | signature             | effect     |
            | charge(amount:later:) | idempotent |
            """, "+ | charge(amount:later:) | nonIdempotent |"),
        symbolCase("a wrong source", symbols, """
            | signature             | source            |
            | charge(amount:later:) | its body, depth 1 |
            """, "+ | charge(amount:later:) | declared          |"),
        symbolCase("a call left out of the lookups", lookups, """
            | call              | effect        |
            | charge(amount: 1) | nonIdempotent |
            """, "the feature has 1 row, and the result has 2 rows"),
        symbolCase("a wrong effect for a lookup", lookups, """
            | call              | effect        |
            | charge(amount: 1) | nonIdempotent |
            | pay()             | nonIdempotent |
            """, "+ | pay()             | none          |"),
        symbolCase("a wrong function for a lookup", lookups, """
            | call              | declaration     |
            | charge(amount: 1) | charge(amount:) |
            | pay()             | none            |
            """, "+ | charge(amount: 1) | charge(amount:later:) |"),
        symbolCase("a column of the table the step doesn't know", symbols, """
            | signature | verdict |
            | pay()     | pure    |
            """, "Its columns can be signature, effect, source."),
        symbolCase("a column of lookups the step doesn't know", lookups, """
            | call  | reason |
            | pay() | none   |
            """, "Its columns can be call, effect, declaration."),
        symbolCase("a table that doesn't name the signatures first", symbols, """
            | effect        | signature |
            | nonIdempotent | pay()     |
            """, "The table's first column is \"signature\"."),
        Case(
            testDescription: "a symbol table asked for before it was built",
            steps: code + "    Then \(lookups)\n      | call |\n",
            failingStep: lookups,
            message: "No symbol table yet"
        ),
    ]

    static let passingForSymbolTable: [Case] = [
        symbolCase("what the table has, in alphabetical order", symbols, """
            | signature             | effect        | source            |
            | charge(amount:later:) | nonIdempotent | declared          |
            | order()               | nonIdempotent | its body, depth 2 |
            | pay()                 | nonIdempotent | its body, depth 1 |
            """, "", when: "effects are followed from function to function"),
        symbolCase("what each call finds", lookups, """
            | call              | effect        | declaration           |
            | charge(amount: 1) | nonIdempotent | charge(amount:later:) |
            | pay()             | none          | none                  |
            """, ""),
    ]

    /// A scenario that makes a table of `code` with the step `when`, and compares what `step` asks with `table`.
    private static func symbolCase(
        _ name: String, _ step: String, _ table: String, _ message: String, when: String = build
    ) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = ["    When " + when, "    Then " + step] + rows + [""]
        return Case(
            testDescription: name,
            steps: code + steps.joined(separator: "\n"),
            failingStep: step,
            message: message
        )
    }
}
