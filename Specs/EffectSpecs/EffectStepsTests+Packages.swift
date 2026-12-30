/// The cases about whole packages, sources of nondeterminism and closures that run on their own, which `theStepFails`
/// and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let verdicts = "the verdicts are:"
    private static let bodies = "the bodies give:"
    private static let sources = "the sources are:"
    private static let ownClosures = "the closures that run on their own are:"

    /// A function that builds a type of the second file, which makes an identifier.
    private static let twoFiles = given("func make() -> Item { Item() }")
        + given("struct Item { let id = UUID() }\nfunc name() -> String { \"item\" }")
        .replacing("Given the Swift file:", with: "And another Swift file:")
    private static let sending = given("func send() { mailer.send() }")
    private static let clock = given("""
        func now() -> Date {
            let now = Date()
            log(UUID(), now)
            return now
        }
        func one() -> Int { 1 }
        """)
    private static let tasks = given("let started = { Task { charge() } }")

    static let failingForPackages: [Case] = [
        packageCase("the facts of another file left out", twoFiles, [
            "construction facts are built from every file", "the purity of every function in every file is inferred",
            verdicts,
        ], """
            | function | verdict |
            | make     | pure    |
            | name     | pure    |
            """, "+ | make     | refuted |"),
        packageCase("facts taken from a file that wasn't read", twoFiles, [
            "construction facts are built from the file", "the purity of every function in every file is inferred",
            verdicts,
        ], """
            | function | verdict |
            | make     | refuted |
            | name     | pure    |
            """, "+ | make     | pure    |"),
        packageCase("another file's functions left out", twoFiles, [
            "the purity of every function in every file is inferred",
            verdicts,
        ], """
            | function | verdict |
            | make     | pure    |
            """, "the feature has 1 row, and the result has 2 rows"),
        packageCase("an effect found with no time left", sending, [
            "effects are followed from function to function, with no time left",
            bodies,
        ], """
            | function | effect        |
            | send     | nonIdempotent |
            """, "+ | send     | none"),
        packageCase("a guess where none is made", sending, [
            "effects are followed from function to function, without guessing",
            bodies,
        ], """
            | function | effect        |
            | send     | nonIdempotent |
            """, "+ | send     | none"),
    ]

    static let failingForSources: [Case] = [
        sourceCase("a source left out", """
            | function | source |
            | now      |        |
            | one      |        |
            """, "+ | now      | Date() |"),
        sourceCase("a source of another kind", """
            | function | kind   |
            | now      | random |
            | one      |        |
            """, "+ | now      | wall clock |"),
        sourceCase("a source on another line", """
            | function | line |
            | now      | 1    |
            | one      |      |
            """, "+ | now      | 2    |"),
        sourceCase("a column of sources the step doesn't know", """
            | function | reason |
            | now      |        |
            """, "Its columns can be function, source, kind, line."),
        sourceCase("a table of sources that doesn't name the functions first", """
            | source | function |
            | Date() | now      |
            """, "The table's first column is \"function\"."),
        packageCase("sources asked for before they were looked for", clock, [sources], """
            | function |
            """, "No sources were looked for yet"),
        closureCase("a closure that runs on its own said not to", """
            | closure | on its own |
            | started | no         |
            | started | no         |
            """, "+ | started | yes        |"),
        closureCase("a closure left out", """
            | closure | on its own |
            | started | no         |
            """, "the feature has 1 row, and the result has 2 rows"),
        closureCase("closures in a table of functions", """
            | function | on its own |
            """, "The table's columns are \"closure\" and \"on its own\"."),
        packageCase("closures asked for before they were checked", tasks, [ownClosures], """
            | closure | on its own |
            """, "No closures were checked yet"),
    ]

    static let passingForPackages: [Case] = [
        packageCase("facts and verdicts of every file", twoFiles, [
            "construction facts are built from every file", "the purity of every function in every file is inferred",
            verdicts,
        ], """
            | function | verdict |
            | make     | refuted |
            | name     | pure    |
            """, ""),
        sourceCase("everything about each source", """
            | function | source | kind       | line |
            | now      | Date() | wall clock | 2    |
            | one      |        |            |      |
            """, ""),
        closureCase("each closure, the outer one first", """
            | closure | on its own |
            | started | no         |
            | started | yes        |
            """, ""),
    ]

    private static func sourceCase(_ name: String, _ table: String, _ message: String) -> Case {
        packageCase(
            name, clock, ["sources of nondeterminism are looked for in every function", sources], table, message
        )
    }

    private static func closureCase(_ name: String, _ table: String, _ message: String) -> Case {
        packageCase(name, tasks, ["every closure is checked for running on its own", ownClosures], table, message)
    }

    /// A scenario that runs `phrases` on `files`: any When steps, and then the Then that is compared with `table`.
    private static func packageCase(
        _ name: String, _ files: String, _ phrases: [String], _ table: String, _ message: String
    ) -> Case {
        let then = phrases.last ?? ""
        let rows = table.split(separator: "\n").map { "      " + $0 }
        let steps = phrases.dropLast().map { "    When " + $0 } + ["    Then " + then] + rows + [""]
        return Case(
            testDescription: name,
            steps: files + steps.joined(separator: "\n"),
            failingStep: then,
            message: message
        )
    }
}
