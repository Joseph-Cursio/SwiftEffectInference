/// The cases about doc comments, which `theStepFails` and `theScenarioPasses` run with the others.
extension EffectStepsTests {
    private static let firstWord = "the first word after \"@lint.context\" is:"
    private static let lineWord = "the word after \"@lint.context\" in each line is:"
    private static let lines = "the doc comments have these lines:"
    /// The comment is after an attribute, where the library gives each line once.
    private static let code = given("@MainActor\n/// @lint.context once\nfunc charge() {}\nlet limit = 5")

    static let failingForScanning: [Case] = [
        scanCase("a wrong word", firstWord, """
            | declaration | word       |
            | charge      | replayable |
            | limit       |            |
            """, "+ | charge      | once       |"),
        scanCase("a word that isn't there", firstWord, """
            | declaration | word |
            | charge      | once |
            | limit       | once |
            """, "the rows differ"),
        scanCase("a declaration without a comment left out", firstWord, """
            | declaration | word |
            | charge      | once |
            """, "the feature has 1 row, and the result has 2 rows"),
        scanCase("a wrong word in a line", lineWord, """
            | line               | word |
            | @lint.context once |      |
            """, "+ | @lint.context once | once |"),
        scanCase("no lines to find a word in", lineWord, "| line | word |", "The table has no lines."),
        scanCase("a line left out", lines, "| declaration | line |", "@lint.context once"),
        scanCase("a table of lines that doesn't name the declarations", lines, """
            | line               |
            | @lint.context once |
            """, "The table's columns are \"declaration\" and \"line\"."),
        Case(
            testDescription: "doc comments asked about before they were read",
            steps: code + "    Then \(lines)\n      | declaration | line |\n",
            failingStep: lines,
            message: "No doc comments were read yet"
        ),
    ]

    static let passingForScanning: [Case] = [
        scanCase("a declaration with a marker, and one without", firstWord, """
            | declaration | word |
            | charge      | once |
            | limit       |      |
            """, ""),
        scanCase("a line with a word, and one without", lineWord, """
            | line               | word |
            | @lint.context once | once |
            | @lint.context      |      |
            """, ""),
    ]

    /// A scenario that reads the doc comments in `code` and compares what `step` checks with `table`.
    private static func scanCase(_ name: String, _ step: String, _ table: String, _ message: String) -> Case {
        let rows = table.split(separator: "\n").map { "      " + $0 }
        return Case(
            testDescription: name,
            steps: code + (["    When the doc comments are read", "    Then " + step] + rows + [""])
                .joined(separator: "\n"),
            failingStep: step,
            message: message
        )
    }
}
