/// The cases about closures, which `theStepFails` and `theScenarioPasses` run with the ones about functions.
extension EffectStepsTests {
    static let closures = given("let sorted = items.sorted { $0 < $1 }\nlet parsed = texts.map { try parse($0) }")
        + "    When the purity of every closure is inferred\n"

    static let failingForClosures: [Case] = [
        Case(
            testDescription: "a closure's wrong verdict",
            steps: closures + """
                    Then the verdicts are:
                      | closure | verdict |
                      | sorted  | pure    |
                      | parsed  | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "+ | parsed  | refuted |"
        ),
        Case(
            testDescription: "a closure's whole-domain reason, which nothing answers",
            steps: closures + """
                    Then the verdicts are:
                      | closure | whole-domain reason |
                      | sorted  |                     |
                      | parsed  |                     |

                """,
            failingStep: "the verdicts are:",
            message: "The table has a column \"whole-domain reason\". Its columns can be closure, verdict, reason."
        ),
        Case(
            testDescription: "closures in a table of functions",
            steps: closures + """
                    Then the verdicts are:
                      | function | verdict |
                      | sorted   | pure    |
                      | parsed   | refuted |

                """,
            failingStep: "the verdicts are:",
            message: "The table has a column \"function\". Its columns can be closure, verdict, reason."
        ),
        Case(
            testDescription: "a closure no constant names",
            steps: given("items.forEach { print($0) }") + """
                    When the purity of every closure is inferred

                """,
            failingStep: "the purity of every closure is inferred",
            message: "A closure isn't in the value of a constant"
        ),
    ]

    static let passingForClosures: [Case] = [
        Case(
            testDescription: "closures, a nested one named by its own constant",
            steps: given("let outer = items.map { item in\n    let inner = { print(item) }\n    return 1\n}") + """
                    When the purity of every closure is inferred
                    Then the verdicts are:
                      | closure | verdict | reason                                    |
                      | outer   | refuted | references the side-effect marker `print` |
                      | inner   | refuted | references the side-effect marker `print` |

                """,
            failingStep: "",
            message: ""
        ),
    ]
}
