import Gherkin
import Testing

/// The step definitions themselves. Each scenario here says something false about the code, so the step that checks it
/// must fail: if it passed, a feature that said the same would pass too, and the documentation would be wrong
/// unnoticed. The scenarios that pass show the failures aren't just a step that always fails.
struct EffectStepsTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// The scenario's steps, indented as under `Scenario:`.
        let steps: String
        /// The text of the step that must stop it.
        let failingStep: String
        /// Words its failure must hold.
        let message: String
    }

    static let twoFunctions = given("func add(_ a: Int, _ b: Int) -> Int { a + b }\nfunc log() { print(\"hi\") }")
    static let inferred = twoFunctions + "    When the purity of every function is inferred\n"
    /// A function that throws only its own errors: pure but partial, with a whole-domain reason and no reason.
    static let throwing = given("func parse(_ text: String) throws -> Int { 0 }")
        + "    When the purity of every function is inferred\n"

    static let failing: [Case] = [
        Case(
            testDescription: "a function left out",
            steps: inferred + """
                    Then the verdicts are:
                      | function | verdict |
                      | add      | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "the feature has 1 row, and the result has 2 rows"
        ),
        Case(
            testDescription: "functions in the wrong order",
            steps: inferred + """
                    Then the verdicts are:
                      | function | verdict |
                      | log      | refuted |
                      | add      | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "the rows differ"
        ),
        Case(
            testDescription: "a wrong verdict",
            steps: inferred + """
                    Then the verdicts are:
                      | function | verdict |
                      | add      | pure    |
                      | log      | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "+ | log      | refuted |"
        ),
        Case(
            testDescription: "a reason given where there is none",
            steps: inferred + """
                    Then the verdicts are:
                      | function | reason      |
                      | add      | has no body |
                      | log      | references the side-effect marker `print` |

                """,
            failingStep: "the verdicts are:",
            message: "the rows differ"
        ),
        Case(
            testDescription: "a wrong whole-domain reason",
            steps: inferred + """
                    Then the verdicts are:
                      | function | whole-domain reason |
                      | add      |                     |
                      | log      | declares `async`    |

                """,
            failingStep: "the verdicts are:",
            message: "the rows differ"
        ),
        Case(
            testDescription: "a column the step doesn't know",
            steps: inferred + """
                    Then the verdicts are:
                      | function | effect |
                      | add      | pure   |
                      | log      | pure   |

                """,
            failingStep: "the verdicts are:",
            message: "The table has a column \"effect\". Its columns can be function, verdict, reason, "
                + "whole-domain reason."
        ),
        Case(
            testDescription: "a table that doesn't name the functions first",
            steps: inferred + """
                    Then the verdicts are:
                      | verdict | function |
                      | pure    | add      |
                      | refuted | log      |

                """,
            failingStep: "the verdicts are:",
            message: "The table's first column is \"function\""
        ),
        Case(
            testDescription: "verdicts asked for before anything was inferred",
            steps: twoFunctions + """
                    Then the verdicts are:
                      | function | verdict |
                      | add      | pure    |
                      | log      | refuted |

                """,
            failingStep: "the verdicts are:",
            message: "Nothing was inferred yet"
        ),
        Case(
            testDescription: "pure but partial written as pure",
            steps: throwing + """
                    Then the verdicts are:
                      | function | verdict |
                      | parse    | pure    |

                """,
            failingStep: "the verdicts are:",
            message: "+ | parse    | pure but partial |"
        ),
        Case(
            testDescription: "the whole-domain reason given as the reason",
            steps: throwing + """
                    Then the verdicts are:
                      | function | reason                                                |
                      | parse    | declares `throws`, so it is not total over its domain |

                """,
            failingStep: "the verdicts are:",
            message: "the rows differ"
        ),
        Case(
            testDescription: "Swift that doesn't parse",
            steps: given("func f( -> Int { 1 }") + """
                    When the purity of every function is inferred

                """,
            failingStep: "the Swift file:",
            message: "The Swift file doesn't parse"
        ),
        Case(
            testDescription: "inferring with no file",
            steps: """
                    When the purity of every function is inferred

                """,
            failingStep: "the purity of every function is inferred",
            message: "No Swift file yet"
        ),
    ]

    static let passing: [Case] = [
        Case(
            testDescription: "verdicts and reasons, in the order of the file",
            steps: inferred + """
                    Then the verdicts are:
                      | function | verdict | reason                                    |
                      | add      | pure    |                                           |
                      | log      | refuted | references the side-effect marker `print` |

                """,
            failingStep: "",
            message: ""
        ),
        Case(
            testDescription: "the whole-domain reason",
            steps: inferred + """
                    Then the verdicts are:
                      | function | whole-domain reason                       |
                      | add      |                                           |
                      | log      | references the side-effect marker `print` |

                """,
            failingStep: "",
            message: ""
        ),
        Case(
            testDescription: "pure but partial, with its whole-domain reason and no reason",
            steps: throwing + """
                    Then the verdicts are:
                      | function | verdict          | reason | whole-domain reason                                   |
                      | parse    | pure but partial |        | declares `throws`, so it is not total over its domain |

                """,
            failingStep: "",
            message: ""
        ),
        Case(
            testDescription: "a function in a type, and a protocol's requirement",
            steps: given("struct S {\n    func twice(_ x: Int) -> Int { x * 2 }\n}\nprotocol P {\n    func f()\n}")
                + """
                    When the purity of every function is inferred
                    Then the verdicts are:
                      | function | verdict | reason               |
                      | twice    | pure    |                      |
                      | f        | refuted | has no body to inspect |

                """,
            failingStep: "",
            message: ""
        ),
    ]

    @Test(arguments: [
        failing, failingForClosures, failingForCapturedWrites, failingForProperties, failingForConstruction,
        failingForLattice,
        failingForAnnotations, failingForScanning, failingForClocks, failingForCallSites, failingForBodies,
        failingForSymbolTable, failingForPackages, failingForSources,
    ].flatMap(\.self))
    func theStepFails(_ glue: Case) async throws {
        let result = try await Self.run(glue.steps)
        let failure = try #require(result.failure, "It passed: \(result.steps.map(\.step.text))")
        #expect(failure.step.text == glue.failingStep)
        guard case let .failed(message) = failure.status else {
            Issue.record("Expected the step to fail, but it is \(failure.status).")
            return
        }
        #expect(message.contains(glue.message), "\(message)")
    }

    @Test(arguments: [
        passing, passingForClosures, passingForCapturedWrites, passingForProperties, passingForConstruction,
        passingForLattice,
        passingForAnnotations, passingForScanning, passingForClocks, passingForCallSites, passingForBodies,
        passingForSymbolTable, passingForPackages,
    ].flatMap(\.self))
    func theScenarioPasses(_ glue: Case) async throws {
        let result = try await Self.run(glue.steps)
        #expect(result.passed, "\(String(describing: result.failure))")
    }

    /// `Given the Swift file:` with `code`, indented as under `Scenario:`.
    static func given(_ code: String) -> String {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map { "      " + $0 }
        return (["    Given the Swift file:", "      \"\"\""] + lines + ["      \"\"\"", ""]).joined(separator: "\n")
    }

    private static func run(_ steps: String) async throws -> ScenarioResult {
        let source = "Feature: F\n  Scenario: S\n" + steps
        let pickle = try #require(PickleCompiler.compile(GherkinParser.parse(source, uri: "glue.feature")).first)
        return await ScenarioRunner(registry: try EffectSteps.registry()) { EffectWorld() }.run(pickle)
    }
}
