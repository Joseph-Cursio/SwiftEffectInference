# Step vocabulary

The phrases the feature files in `Features/` may use, what each one means to a reader, and what its step definition does. Keep the list small: a new phrase belongs here only when no existing one can say it. Steps describe what a user of the library sees (the code, and what the public API answers about it), never how the library is built.

The step definitions are in `EffectSpecs/EffectSteps.swift`, and those about how effects combine in `EffectSpecs/EffectSteps+Lattice.swift`: exactly the phrases below, and the state a scenario builds up is in `EffectSpecs/EffectWorld.swift`. `EffectSpecs/EffectStepsTests.swift` runs each Then against a scenario that says something false, so a check that stopped checking would fail there. The steps use only the library's public API, with a plain `import SwiftEffectInference`, as a consumer would. Each scenario gets a world of its own, so scenarios run in parallel.

A phrase is literal text with four parameters: `{int}`, `{float}`, `{word}` (anything up to whitespace) and `{string}` (in double or single quotes, which the value leaves out). That is SwiftGherkin's subset of Cucumber Expressions: `(s)` and `/` are literal, not optional text or alternatives, and `\{` stands for a brace. A phrase matches a step's whole text, whatever its keyword. A step two phrases match fails as ambiguous.

## Steps the features use now

### Given

| Phrase | Means | Step definition |
|---|---|---|
| `Given the Swift file:` and a `"""swift` doc string | The one file the library reads. Code that doesn't parse fails the step, as the parser would repair it and the library would judge the repaired code. | `Parser.parse(source:)` of the doc string, which must have no error. |

### When

| Phrase | Means | Step definition |
|---|---|---|
| `When construction facts are built from the file` | What constructing each type in the file runs is worked out, and every purity step after this one uses it. The file stands for all of a package's sources. | `ConstructionFacts.build(from:)` of the file. |
| `When the purity of every function is inferred` | `PurityInferrer` judges each function the file declares, in the order of the file: functions in types, nested functions and protocol requirements included. | A `PurityInferrer`, with the construction facts if they were built and none otherwise, asked `verdict(for:)`, `refutation(for:)` and `wholeDomainRefutation(for:)` about every `FunctionDeclSyntax` in the file. |
| `When the purity of every closure is inferred` | `PurityInferrer` judges each closure in the file, nested ones included, in the order of the file. Each must be in the value of a constant, whose name the table uses. | A `PurityInferrer`, with the construction facts if they were built and none otherwise, asked `isPure(_:)` and `refutation(for:)` about every `ClosureExprSyntax` in the file. |
| `When the purity of every property with accessors is inferred` | `PurityInferrer` judges each computed or observed property and each subscript in the file, local ones and protocol requirements included, in the order of the file. A stored property without accessors isn't asked about. | A `PurityInferrer`, with the construction facts if they were built and none otherwise, asked `isPure(_:)` and `refutation(for:)` about every `AccessorBlockSyntax` in the file. |

### Then

The tables of verdicts list every function, every closure, or every property with accessors, in the order of the file. A table with fewer or more rows than there are fails.

| Phrase | Means | Step definition |
|---|---|---|
| `Then the verdicts are:` and a table whose first column is `function`, then any of `verdict`, `reason` and `whole-domain reason` | Each function by name, with what the oracle says about it. **verdict** is `pure`, `pure but partial` (it throws, so it has no answer for some inputs, but is deterministic where it has one) or `refuted`. **reason** is why it is refuted, as a diagnostic would say it; empty when it isn't. **whole-domain reason** is why it isn't pure over every input, the stricter question `isPure` and `inferredEffect(for:)` answer, which a `throws` function always fails; empty when it is pure. Any other column fails. | `verdict(for:)`, `refutation(for:)?.description` and `wholeDomainRefutation(for:)?.description`. |
| The same phrase after closures, and a table whose first column is `closure`, then any of `verdict` and `reason` | Each closure by the name of the innermost constant it is in: `sorted` for `let sorted = items.sorted { … }`. A closure is only ever `pure` or `refuted`, and has no whole-domain reason. Any other column fails. | `isPure(_:)` and `refutation(for:)?.description`. |
| The same phrase after properties, and a table whose first column is `property`, then any of `verdict` and `reason` | Each property by name, and each subscript as `subscript`. A property is only ever `pure` or `refuted`, and has no whole-domain reason. Any other column fails. | `isPure(_:)` and `refutation(for:)?.description`. |
| `Then constructing these types is refuted:` and a table with the columns `type` and `reason` | Every type that some way of constructing refutes, in alphabetical order, with the reason a diagnostic at the type would give. A nested type has its outer type in front: `Shop.Cart`. A table with fewer or more rows than there are fails. | `ConstructionFacts.refutedTypeNames`, and `refutation(constructing:)?.description` for each. |

The steps about the effects themselves need no file and no When. An effect is written as the name of its case in `Effect`: `pure`, `observational`, `idempotent`, `externallyIdempotent` or `nonIdempotent`. One that names the parameter that takes the key is written `externallyIdempotent(by: token)`.

| Phrase | Means | Step definition |
|---|---|---|
| `Then the effects, the safest first, are:` and a table with the columns `effect` and `rank` | Every effect, in the order of its rank. A table that leaves one out fails. | `Effect.rank` of each. |
| `Then combining two effects gives:` and a table with a column and a row for every effect | What the effect at the start of the row, combined with the one at the top of the column, gives. The first column is headed `combined with`. A table that leaves out an effect's row or column fails. | The row's effect, asked `lub(_:)` with the column's. |
| `Then combining lists of effects gives:` and a table with the columns `effects` and `combined` | What each list of effects, with commas between them, combines to. An empty cell is an empty list, and `none` means the list has no combined effect. | `Effect.lub(of:)` of each list. |

### Tags

| Tag | Means |
|---|---|
| `@undecided` | The scenario states what happens today, which may not be what should happen. Its comment says what the question is. It runs like any other scenario, and its test case's name ends in `[@undecided]`. |
| `@wip` | The scenario isn't expected to pass yet. Its failure is recorded as a known issue, and once it passes the test fails at the scenario's line, saying to take the tag off. |
