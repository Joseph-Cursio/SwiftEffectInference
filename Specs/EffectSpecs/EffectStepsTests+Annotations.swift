/// The cases about annotations, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let annotations = "the annotations say:"
    private static let attributes = "the attributes that declare an effect are:"
    private static let code = given("@Idempotent func save() {}\n@EffectUnknown let sync = { call() }")

    static let failingForAnnotations: [Case] = [
        annotationCase("a declaration left out", """
            | declaration | effect     |
            | save        | idempotent |
            """, "the feature has 1 row, and the result has 2 rows"),
        annotationCase("a wrong effect", """
            | declaration | effect |
            | save        | pure   |
            | sync        | none   |
            """, "+ | save        | idempotent |"),
        annotationCase("an effect given where there is none", """
            | declaration | effect        |
            | save        | idempotent    |
            | sync        | nonIdempotent |
            """, "the rows differ"),
        annotationCase("an unknown effect missed", """
            | declaration | unknown |
            | save        | no      |
            | sync        | no      |
            """, "+ | sync        | yes     |"),
        annotationCase("a claim about the clock that isn't there", """
            | declaration | clock-deterministic |
            | save        | yes                 |
            | sync        | no                  |
            """, "the rows differ"),
        annotationCase("a column of annotations the step doesn't know", """
            | declaration | verdict |
            | save        | pure    |
            """, "Its columns can be declaration, effect, unknown, clock-deterministic."),
        annotationCase("a table that doesn't name the declarations first", """
            | effect     | declaration |
            | idempotent | save        |
            """, "The table's first column is \"declaration\"."),
        Case(
            testDescription: "annotations asked for before they were read",
            steps: code + "    Then \(annotations)\n      | declaration |\n",
            failingStep: annotations,
            message: "No annotations were read yet"
        ),
        Case(
            testDescription: "an attribute for something that isn't an effect",
            steps: "    Given \(attributes)\n      | attribute | effect |\n      | Maybe | unknown |\n",
            failingStep: attributes,
            message: "\"unknown\" isn't an effect."
        ),
        Case(
            testDescription: "an attribute with no effect",
            steps: "    Given \(attributes)\n      | attribute | effect |\n      | Maybe | |\n",
            failingStep: attributes,
            message: "\"Maybe\" needs one effect."
        ),
        Case(
            testDescription: "an attribute with a key's name, which only the code can give",
            steps: "    Given \(attributes)\n      | attribute | effect |\n"
                + "      | Keyed | externallyIdempotent(by: token) |\n",
            failingStep: attributes,
            message: "\"Keyed\" can't name a key"
        ),
    ]

    static let passingForAnnotations: [Case] = [
        annotationCase("every column, for a function and a variable", """
            | declaration | effect     | unknown | clock-deterministic |
            | save        | idempotent | no      | no                  |
            | sync        | none       | yes     | no                  |
            """, ""),
    ]

    /// A scenario that reads the annotations in `code` and compares them with `table`.
    private static func annotationCase(_ name: String, _ table: String, _ message: String) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = (["    When the annotations are read", "    Then " + annotations] + rows + [""])
        return Case(
            testDescription: name,
            steps: code + steps.joined(separator: "\n"),
            failingStep: annotations,
            message: message
        )
    }
}
