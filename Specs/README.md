# Specs: living documentation

What SwiftEffectInference does, written as Gherkin scenarios that run as tests, so the documentation can't quietly become wrong. Each scenario gives some Swift code and says exactly what the library's public API answers about it. `lattice.feature` gives no code, as it is about the effects themselves, and neither do three scenarios in `annotations/scanning.feature`, which give single comment lines.

**Looking for what the library lets you do, and what is missing?** [OUTCOMES.md](OUTCOMES.md) groups these features by that. The list below goes by the part of the library they are about.

**Status: executed by `swift test`.** Every scenario is a test case of the `EffectSpecs` target, run against the library through its public API, and `Scripts/check.sh` runs them with the unit tests. A file that doesn't parse fails the run, naming its file and line, rather than being left out.

## Running them

```
swift test --filter '^EffectSpecs\.'      # the scenarios, and the tests of their steps
```

Each scenario's test case is named by its file, line and name, such as `functions.feature:15 Arithmetic is pure`; an outline's line is its example row's. A failure says which step failed and why, with the feature's rows beside the actual ones, and points at the step's line in the `.feature` file, so Xcode opens the feature there. A step no definition matches fails too, with the definition to write, and so does a scenario with no steps.

## Layout

```
Specs/
  README.md          this file
  STEPS.md           the step vocabulary: every phrase a feature may use, and what it does
  OUTCOMES.md        what a tool's author should be able to do, which features serve that, and what falls short
  Features/
    annotations/     EffectAnnotationParser
    bodies/          BodyEffectInferrer and EffectSymbolTable
    call-sites/      CallSiteEffectInferrer
    purity/          PurityInferrer
    clock-determinism.feature        ClockDeterminismRefuter
    explaining-answers.feature       PurityRefutation, and the reasons for effects
    lattice.feature                  Effect
    nondeterminism-sources.feature   NondeterminismSources
    retrying-handlers.feature        EffectSymbolTable, on whole request handlers
    symbol-table.feature             EffectSymbolTable
    where-the-answers-differ.feature  PurityInferrer and EffectSymbolTable, side by side
  EffectSpecs/       the EffectSpecs target: the step definitions, their own tests, the tests that run every feature, and a check that OUTCOMES.md
                     lists every feature and that each @wip or @undecided scenario links its issue
```

So far: [purity/functions.feature](Features/purity/functions.feature), what `PurityInferrer` says about a function: when it is pure, pure but partial or refuted, which reason it gives, and in what order it looks. [purity/closures.feature](Features/purity/closures.feature), what it says about a closure: what counts as writing to a capture, and the effects Swift infers, when a closure throws or suspends without writing `throws` or `async`. [purity/captured-writes.feature](Features/purity/captured-writes.feature), which capture a closure writes to, asked on its own rather than as a reason why it isn't pure. [purity/markers.feature](Features/purity/markers.feature), which names count as side effects or nondeterminism, in what form, and when a `Date` that only names a type doesn't. [purity/accessors.feature](Features/purity/accessors.feature), what it says about a computed property or a subscript: what its getter may do, and which accessors refute it whatever they do. [purity/construction.feature](Features/purity/construction.feature), what `ConstructionFacts` adds: which code runs when a type is constructed, which calls count as constructing it, and which type a name is taken for. [lattice.feature](Features/lattice.feature), the five effects `Effect` has, their order, and what several combine to. [annotations/](Features/annotations), what `EffectAnnotationParser` reads that an author wrote: an effect in a [doc comment](Features/annotations/doc-comments.feature) or an [attribute](Features/annotations/attributes.feature), and the two [claims that aren't effects](Features/annotations/other-claims.feature); and what it offers to a tool that [reads markers of its own](Features/annotations/scanning.feature). [clock-determinism.feature](Features/clock-determinism.feature), what `ClockDeterminismRefuter` holds against the claim that a function is clock-deterministic: where its body gets the time without being given it. [call-sites/](Features/call-sites), what `CallSiteEffectInferrer` guesses about a call to a function that declares no effect: from its [name](Features/call-sites/names.feature), when it is on one of the standard library's [collections](Features/call-sites/collections.feature), and when it belongs to a [framework](Features/call-sites/frameworks.feature) the file imports. [bodies/](Features/bodies), the effect `EffectSymbolTable` and `BodyEffectInferrer` work out for a function that declares none: [which calls](Features/bodies/calls.feature) in its body count, what they [add up to](Features/bodies/combining.feature), and how effects are [followed](Features/bodies/following.feature) from function to function. [symbol-table.feature](Features/symbol-table.feature), what `EffectSymbolTable` collects from all files, how a call finds the function it reaches when it leaves out arguments or ends in a closure, and what happens when several functions fit.

Those are the features that a map of the library planned (see `docs/living-docs-review-2026-12.md`). The others were added with [OUTCOMES.md](OUTCOMES.md), to show what a tool runs into when it uses the library:

- **Purity:** [a whole package](Features/purity/whole-package.feature), judged with facts from all its files; [names the library doesn't know](Features/purity/library-effects.feature); [functions that change something](Features/purity/changing-state.feature); and [pure functions that are refuted](Features/purity/over-cautious.feature) all the same.
- **Effects:** [whole request handlers](Features/retrying-handlers.feature); [filling a value the function made](Features/call-sites/local-values.feature); [unsafe calls that aren't recognised](Features/call-sites/unsafe-calls-missed.feature); [functions of the same name](Features/bodies/shared-names.feature); [following effects without guessing](Features/bodies/without-guessing.feature), and [running out of time](Features/bodies/time-limit.feature) while doing so; and [mistakes in an annotation](Features/annotations/mistakes.feature).
- **For a tool of your own:** [reasons it can show](Features/explaining-answers.feature); [where a function gets the time or chance](Features/nondeterminism-sources.feature), which `NondeterminismSources` finds; [closures that run on their own](Features/bodies/closures-on-their-own.feature), as `EscapingClosurePolicy` lists them; and [where the two answers about one function differ](Features/where-the-answers-differ.feature).

The parser and runner are [SwiftGherkin](https://github.com/Joseph-Cursio/SwiftGherkin)'s, not Cucumber's: a package with no dependencies of its own, which only the `EffectSpecs` target uses, so a package that depends on this one never fetches it. It reads English keywords only, and its step phrases are a subset of Cucumber Expressions (STEPS.md says which). It is stricter than Cucumber wherever a slip would let a scenario pass having checked nothing: a scenario with no steps fails, an outline needs at least one example row, and a line under a Scenario, Background or Examples that looks like a step or keyword written wrongly (`then` in lower case, `Scenario` without its colon) is a parse error, not description.

## Reading a feature

- A `Rule:` groups the scenarios that show one rule.
- Tables list every function, closure or property with accessors in the file, in the order of the file.
- A comment above a scenario says where the docs say otherwise.
- `@undecided` marks a scenario that states what happens today, which may not be what should happen. Its comment says what the question is, and links its GitHub issue. It runs like any other.
- `@wip` marks a scenario that isn't expected to pass yet, and its comment links its GitHub issue. Its failure is recorded as a known issue, and once it passes the test fails at the scenario's line, saying to take the tag off.
