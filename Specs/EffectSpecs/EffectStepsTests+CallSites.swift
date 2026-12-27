/// The cases about calls, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let calls = "the calls are:"
    private static let code = given("import Foundation\nsend(1)\nJSONDecoder()\nlook()")

    static let failingForCallSites: [Case] = [
        callCase("a call left out", """
            | call | effect        |
            | send | nonIdempotent |
            """, "the feature has 1 row, and the result has 3 rows"),
        callCase("a wrong effect for a call", """
            | call        | effect        |
            | send        | idempotent    |
            | JSONDecoder | idempotent    |
            | look        | none          |
            """, "+ | send        | nonIdempotent |"),
        callCase("a guess where there is none", """
            | call        | effect        |
            | send        | nonIdempotent |
            | JSONDecoder | idempotent    |
            | look        | observational |
            """, "+ | look        | none          |"),
        callCase("a wrong reason for a guess", """
            | call        | reason                                                  |
            | send        | from the callee name `post`                             |
            | JSONDecoder | from the known-idempotent Foundation type `JSONDecoder` |
            | look        |                                                         |
            """, "the rows differ"),
        callCase("a column of calls the step doesn't know", """
            | call | verdict |
            | send | pure    |
            """, "Its columns can be call, effect, reason."),
        callCase("a table that doesn't name the calls first", """
            | effect        | call |
            | nonIdempotent | send |
            """, "The table's first column is \"call\"."),
        Case(
            testDescription: "calls asked for before they were looked at",
            steps: code + "    Then \(calls)\n      | call |\n",
            failingStep: calls,
            message: "No calls were looked at yet"
        ),
        Case(
            testDescription: "rules for a framework the library doesn't know",
            steps: "    Given only the rules for \"Foundation, Vapour\" are turned on\n",
            failingStep: "only the rules for \"Foundation, Vapour\" are turned on",
            message: "The library has no rules for Vapour."
        ),
    ]

    static let passingForCallSites: [Case] = [
        callCase("effects and reasons, in the order of the file", """
            | call        | effect        | reason                                                  |
            | send        | nonIdempotent | from the callee name `send`                             |
            | JSONDecoder | idempotent    | from the known-idempotent Foundation type `JSONDecoder` |
            | look        | none          |                                                         |
            """, ""),
    ]

    /// A scenario that looks at the calls in `code` and compares them with `table`.
    private static func callCase(_ name: String, _ table: String, _ message: String) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = ["    When the effect of every call is inferred", "    Then " + calls] + rows + [""]
        return Case(
            testDescription: name,
            steps: code + steps.joined(separator: "\n"),
            failingStep: calls,
            message: message
        )
    }
}
