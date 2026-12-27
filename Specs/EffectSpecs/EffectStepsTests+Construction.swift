/// The cases about construction facts, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    static let note = given("""
        struct Note { let id = UUID() }
        struct Page { let number = 1 }
        func note() -> Note { Note() }
        """)
    static let factsBuilt = note + "    When construction facts are built from the file\n"
    static let noteReason = "constructs `Note`, and the default value of its stored property `id` "
        + "references the nondeterminism marker `UUID`"

    static let failingForConstruction: [Case] = [
        Case(
            testDescription: "a refuted type left out",
            steps: factsBuilt + """
                    Then constructing these types is refuted:
                      | type | reason |

                """,
            failingStep: "constructing these types is refuted:",
            message: "the feature has 0 rows, and the result has 1 row"
        ),
        Case(
            testDescription: "a refuted type's wrong reason",
            steps: factsBuilt + """
                    Then constructing these types is refuted:
                      | type | reason |
                      | Note | none   |

                """,
            failingStep: "constructing these types is refuted:",
            message: "the rows differ"
        ),
        Case(
            testDescription: "a table of types without its reasons",
            steps: factsBuilt + """
                    Then constructing these types is refuted:
                      | type |
                      | Note |

                """,
            failingStep: "constructing these types is refuted:",
            message: "The table's columns are \"type\" and \"reason\"."
        ),
        Case(
            testDescription: "types asked for before the facts were built",
            steps: note + """
                    Then constructing these types is refuted:
                      | type | reason |

                """,
            failingStep: "constructing these types is refuted:",
            message: "No construction facts yet"
        ),
        Case(
            testDescription: "a verdict that ignores the facts",
            steps: factsBuilt + """
                    When the purity of every function is inferred
                    Then the verdicts are:
                      | function | verdict |
                      | note     | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "+ | note     | refuted |"
        ),
    ]

    static let passingForConstruction: [Case] = [
        Case(
            testDescription: "a refuted type, and a function that constructs it",
            steps: factsBuilt + """
                    Then constructing these types is refuted:
                      | type | reason |
                      | Note | \(noteReason) |
                    When the purity of every function is inferred
                    Then the verdicts are:
                      | function | verdict | reason |
                      | note     | refuted | \(noteReason) |

                """,
            failingStep: "",
            message: ""
        ),
        Case(
            testDescription: "a function judged without the facts",
            steps: note + """
                    When the purity of every function is inferred
                    Then the verdicts are:
                      | function | verdict |
                      | note     | pure    |

                """,
            failingStep: "",
            message: ""
        ),
    ]
}
