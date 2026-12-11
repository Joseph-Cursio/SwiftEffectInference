# Step vocabulary

The phrases the feature files in `Features/` may use, what each one means to a reader, and what its step definition does. Keep the list small: a new phrase belongs here only when no existing one can say it. Steps describe what a user of the library sees (the code, and what the public API answers about it), never how the library is built.

The step definitions are in `EffectSpecs/EffectSteps.swift`, exactly the phrases below, and the state a scenario builds up is in `EffectSpecs/EffectWorld.swift`. `EffectSpecs/EffectStepsTests.swift` runs each Then against a scenario that says something false, so a check that stopped checking would fail there. The steps use only the library's public API, with a plain `import SwiftEffectInference`, as a consumer would. Each scenario gets a world of its own, so scenarios run in parallel.

A phrase is literal text with four parameters: `{int}`, `{float}`, `{word}` (anything up to whitespace) and `{string}` (in double or single quotes, which the value leaves out). That is SwiftGherkin's subset of Cucumber Expressions: `(s)` and `/` are literal, not optional text or alternatives, and `\{` stands for a brace. A phrase matches a step's whole text, whatever its keyword. A step two phrases match fails as ambiguous.

## Steps the features use now

### Given

| Phrase | Means | Step definition |
|---|---|---|
| `Given the Swift file:` and a `"""swift` doc string | The one file the library reads. Code that doesn't parse fails the step, as the parser would repair it and the library would judge the repaired code. | `Parser.parse(source:)` of the doc string, which must have no error. |

### When

| Phrase | Means | Step definition |
|---|---|---|
| `When the purity of every function is inferred` | `PurityInferrer` judges each function the file declares, in the order of the file: functions in types, nested functions and protocol requirements included. | A `PurityInferrer()`, with no construction facts, asked `verdict(for:)`, `refutation(for:)` and `wholeDomainRefutation(for:)` about every `FunctionDeclSyntax` in the file. |

### Then

The tables list every function, in the order of the file. A table with fewer or more rows than there are functions fails.

| Phrase | Means | Step definition |
|---|---|---|
| `Then the verdicts are:` and a table whose first column is `function`, then any of `verdict`, `reason` and `whole-domain reason` | Each function by name, with what the oracle says about it. **verdict** is `pure`, `pure but partial` (it throws, so it has no answer for some inputs, but is deterministic where it has one) or `refuted`. **reason** is why it is refuted, as a diagnostic would say it; empty when it isn't. **whole-domain reason** is why it isn't pure over every input, the stricter question `isPure` and `inferredEffect(for:)` answer, which a `throws` function always fails; empty when it is pure. Any other column fails. | `verdict(for:)`, `refutation(for:)?.description` and `wholeDomainRefutation(for:)?.description`. |

### Tags

| Tag | Means |
|---|---|
| `@undecided` | The scenario states what happens today, which may not be what should happen. Its comment says what the question is. It runs like any other scenario, and its test case's name ends in `[@undecided]`. |
| `@wip` | The scenario isn't expected to pass yet. Its failure is recorded as a known issue, and once it passes the test fails at the scenario's line, saying to take the tag off. |
