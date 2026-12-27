/// The cases about properties, which `theStepFails` and `theScenarioPasses` run with the ones about functions.
extension EffectStepsTests {
    static let properties = given("var twice: Int { count * 2 }\nvar seen: Int = 0 { didSet { } }")
        + "    When the purity of every property with accessors is inferred\n"

    static let failingForProperties: [Case] = [
        Case(
            testDescription: "a property's wrong verdict",
            steps: properties + """
                    Then the verdicts are:
                      | property | verdict |
                      | twice    | pure    |
                      | seen     | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "+ | seen     | refuted |"
        ),
        Case(
            testDescription: "a property left out",
            steps: properties + """
                    Then the verdicts are:
                      | property | verdict |
                      | twice    | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "the feature has 1 row, and the result has 2 rows"
        ),
        Case(
            testDescription: "a property's whole-domain reason, which nothing answers",
            steps: properties + """
                    Then the verdicts are:
                      | property | whole-domain reason |
                      | twice    |                     |
                      | seen     |                     |

                """,
            failingStep: "the verdicts are:",
            message: "The table has a column \"whole-domain reason\". Its columns can be property, verdict, reason."
        ),
        Case(
            testDescription: "accessors that no name goes with",
            steps: given("var (first, second): (Int, Int) { (1, 2) }") + """
                    When the purity of every property with accessors is inferred

                """,
            failingStep: "the purity of every property with accessors is inferred",
            message: "Some accessors belong to no named property or subscript"
        ),
    ]

    static let passingForProperties: [Case] = [
        Case(
            testDescription: "a property, a subscript and a local property, but not a stored one",
            steps: given("""
                struct Page {
                    let lines: [Int]
                    var count: Int { var half: Int { 1 }; return half * 2 }
                    subscript(index: Int) -> Int { print(index); return index }
                }
                """) + """
                    When the purity of every property with accessors is inferred
                    Then the verdicts are:
                      | property  | verdict | reason                                    |
                      | count     | pure    |                                           |
                      | half      | pure    |                                           |
                      | subscript | refuted | references the side-effect marker `print` |

                """,
            failingStep: "",
            message: ""
        ),
    ]
}
