/// The cases about how effects combine, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let order = "the effects, the safest first, are:"
    private static let pairs = "combining two effects gives:"
    private static let lists = "combining lists of effects gives:"

    static let failingForLattice: [Case] = [
        latticeCase("an effect left out", order, """
            | effect        | rank |
            | pure          | 0    |
            | observational | 1    |
            """, "the feature has 2 rows, and the result has 5 rows"),
        latticeCase("two effects in the wrong order", order, """
            | effect               | rank |
            | observational        | 0    |
            | pure                 | 1    |
            | idempotent           | 2    |
            | externallyIdempotent | 3    |
            | nonIdempotent        | 4    |
            """, "the rows differ"),
        latticeCase("effects without their ranks", order, """
            | effect |
            | pure   |
            """, "The table's columns are \"effect\" and \"rank\"."),
        latticeCase("pairs with an effect's column left out", pairs, """
            | combined with | pure |
            | pure          | pure |
            """, "The table's columns are combined with, pure, observational"),
        latticeCase("pairs with an effect's row left out", pairs, """
            | combined with | pure | observational | idempotent | externallyIdempotent | nonIdempotent |
            | pure          | pure | observational | idempotent | externallyIdempotent | nonIdempotent |
            """, "the feature has 1 row, and the result has 5 rows"),
        latticeCase("a list with a wrong result", lists, """
            | effects                   | combined |
            | pure, idempotent          | pure     |
            """, "+ | pure, idempotent | idempotent |"),
        latticeCase("a key that isn't the one kept", lists, """
            | effects                                                      | combined                    |
            | externallyIdempotent(by: one), externallyIdempotent(by: two) | externallyIdempotent(by: two) |
            """, "the rows differ"),
        latticeCase("an empty list called pure", lists, """
            | effects | combined |
            |         | pure     |
            """, "the rows differ"),
        latticeCase("a word that isn't an effect", lists, """
            | effects       | combined |
            | pure, unknown | pure     |
            """, "\"unknown\" isn't an effect."),
        latticeCase("no lists at all", lists, """
            | effects | combined |
            """, "The table has no lists to combine."),
    ]

    static let passingForLattice: [Case] = [
        latticeCase("lists, one with a key and one empty", lists, """
            | effects                                 | combined                        |
            | externallyIdempotent(by: token), pure   | externallyIdempotent(by: token) |
            |                                         | none                            |
            """, ""),
    ]

    /// A scenario of the one step `phrase` with `table`.
    private static func latticeCase(_ name: String, _ phrase: String, _ table: String, _ message: String) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = (["    Then " + phrase] + rows + [""]).joined(separator: "\n")
        return Case(testDescription: name, steps: steps, failingStep: phrase, message: message)
    }
}
