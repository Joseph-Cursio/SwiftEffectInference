# SwiftEffectInference

Shared static-analysis library for classifying Swift functions and call sites by their **side-effect character** along a five-tier lattice:

```
pure < observational < idempotent < externally_idempotent < non_idempotent
```

`pure` (referential transparency — no side effects, deterministic, total) is the bottom: strictly stronger than `observational`, which permits reads/logging. The upper four tiers classify *retry-safety*; `pure` adds the *referential-transparency* axis a property-based test needs.

> **Status:** In use. The engines have been lifted from [SwiftProjectLint](https://github.com/Joseph-Cursio/SwiftProjectLint) per the migration plan in §10, and both consumers below compile against them. The full design lives in [`docs/SwiftEffectInference Design v0.2.md`](docs/SwiftEffectInference%20Design%20v0.2.md).

## The engines

- **`PurityInferrer`** — the canonical purity oracle for the toolchain. Answers `inferredEffect(for:)`, `verdict(for:)` (`pure` · `pureButPartial` · `refuted`, separating transparency from totality), and `isPure` over functions, closures and accessor blocks. Purity is a *conjunctive* property, so this **refutes** purity and never establishes it. It rejects on side-effect and nondeterminism markers, on a file read spelled `String(contentsOf:)` or the like, on `async`, on a body-less declaration, on a `try` in a throwing function, on a default value that would itself be rejected, and on a trap: `!`, `try!`, `as!`, or a call to `fatalError`, `precondition`, `preconditionFailure`, `assert` or `assertionFailure`. A closure is also rejected for writing to a name it captured (assigning to it, passing it `inout`, or calling a standard-library mutating method on it) and for an `await` or an unhandled `throw` or `try`, and a computed property for any accessor but a getter, or for a getter that declares `throws`. **It reads only the function's own text:** calls to other functions aren't followed, reading or changing state isn't looked at, and neither are other ways to trap, such as division, a subscript, overflow, `exit` or `abort`. Within what it reads, doubt refutes. The markers are matched by identifier token, blind to argument labels, which over-refutes on purpose — `Date(timeIntervalSince1970:)` refutes alongside `Date()`, because a false refutation is the safe failure mode and a false `.pure` is not. Clock and settings reads that spell no `Date` are matched as well, by name or by shape: `timeIntervalSinceNow`, `isDateInToday`, `autoupdatingCurrent`, a base-less `.now` or `.current`, `Calendar.current`, a called `formatted(…)`, `DateInterval()` and `NSUUID()`, and a time zone's readers given no instant. These count with their module or `.init` written out too, as `Swift.ContinuousClock()` and `Foundation.Calendar.current` do. One exception runs the other way ([#30](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/30)): a `Date` or `UUID` that only names the type — a local's annotation, a nested signature, a conditional cast, an empty `[Date: Int]()` — no longer refutes, but only in a body whose every name is a local, a known-inert library name or a package declaration the module can judge; anything it cannot account for keeps the token refuting. A consumer wanting to *claim* `.pure` must take the meet with its own refuter for what this one doesn't read.
- **`ConstructionFacts`** — what constructing each of a package's types runs: stored-property defaults, initializer bodies and defaulted parameters, and superclasses. Built once from the package's production sources (`ConstructionFacts.build(from:)`) and handed to `PurityInferrer(constructionFacts:)`, it lets the oracle see the `UUID()` in `struct Recommendation: Identifiable { let id = UUID() }` from a function that only writes `Recommendation(title:)` — refuted with `.refutingConstruction(type:via:cause:)`. Only a construction counts, never a mention of the type, and any doubt about which type a name means refutes. `PurityInferrer()` uses `.empty` and answers exactly as without it; a consumer should pass the same table to every inferrer it creates.
- **`EffectAnnotationParser`** — read declared effects from `/// @lint.effect …` doc-comment grammar **and** [`swiftidempotency`](https://github.com/Joseph-Cursio/swiftidempotency)'s attribute grammar (`@Pure`, `@Idempotent`, `@NonIdempotent`, `@Observational`, `@ExternallyIdempotent(by:)`). Recognized attribute names are configurable. The doc-comment-only `/// @lint.effect transactional_idempotent` tier (parallel to `externallyIdempotent` in SwiftIdempotency's non-linear lattice) is *recognized* but conservatively projected onto `non_idempotent` to keep this lattice linear — see the decision note on `Effect`. The parser also recognizes an **orthogonal clock-determinism marker** (`/// @lint.determinism clock_deterministic` or `@ClockDeterministic`, surfaced via `isClockDeterministic(declaration:)`, not via `Effect`): a user claim that an `async` function is deterministic given an injected `Clock`. It deliberately does not touch the lattice — `.pure` implies synchronous — and exists so downstream consumers can relax async vetoes only where the claim is present; its runtime counterpart is SwiftPropertyLaws' `TimedAsyncSequence` law family.
- **`CallSiteEffectInferrer`** — classify call expressions by callee name + the file's imports. Framework-gated detection for FluentKit, Hummingbird, Vapor, AWSLambdaRuntime, and TCA; receiver-shape rules; CamelCase verb-prefix matching; stdlib-collection exclusion.
- **`BodyEffectInferrer`** — body-based call-graph inference; computes the lub of direct callees' effects with depth tracking. A callee whose effect isn't known is left out, except that `.pure` needs all of them known, and nothing else in the body against it. Closure boundaries (`Task { }`, `withTaskGroup`, `Task.detached`, SwiftUI `.task { }`) are not recursed into. `EscapingClosurePolicy` says which those are, and is public so that a consumer walking bodies itself stops at the same ones. Each `BodyInference` carries an `Anchor` (`.declared` / `.heuristic`) so a consumer can tell an author's annotation from a name-or-framework guess, and decline the guess if it wants to.

A unified **`EffectSymbolTable`** resolves declared and inferred effects with collision-withdrawal semantics.

## Consumers (today)

- **[SwiftProjectLint](https://github.com/Joseph-Cursio/SwiftProjectLint)** — uses the inferrers to feed lint rule enforcement (violations fire when annotated functions call functions at odds with declared effects).
- **[SwiftInferProperties](https://github.com/Joseph-Cursio/SwiftInferProperties)** — meets `PurityInferrer` with its own reducer-purity refuter to decide which functions a generated property test may safely run, and to surface "consider adding `/// @lint.effect pure`" advice for human review.

Both embed this library rather than shelling out to it — there is no CLI and no process boundary, which is the architectural point: the linter and the inference engine consult one purity oracle, so they cannot disagree about what is pure. That only holds while they pin the same revision, and this package carries no version tags, so both pin by revision.

The annotation grammars themselves are emitted by **[swiftidempotency](https://github.com/Joseph-Cursio/swiftidempotency)** (no inference dependency — it's a one-way producer).

## Behavior

[Specs/Features](Specs/Features) says exactly what the library answers about a piece of Swift, as Gherkin scenarios that run as tests, so they can't drift from the code the way prose can. So far, [purity/functions.feature](Specs/Features/purity/functions.feature) shows when `PurityInferrer` calls a function pure, pure but partial or refuted, which reason it gives, and in what order it looks, and [purity/markers.feature](Specs/Features/purity/markers.feature) lists the names it takes for a side effect or nondeterminism. [Specs/README.md](Specs/README.md) says how to read and run them, and [docs/living-docs-review-2026-12.md](docs/living-docs-review-2026-12.md) where the docs and the code were found to disagree.

## Build & test

```sh
Scripts/check.sh
```

This builds from scratch and runs every test. There is no GitHub workflow, so run it before every merge.

`swift test --filter '^EffectSpecs\.'` runs only the specs. The unit tests (SwiftEffectInferenceTests) cover the lattice laws, both annotation grammars, purity refutation, call-site and body inference, and symbol-table resolution, plus cost budgets guarding the whole-domain purity path and the construction table's build.

`swift package clean` matters: a partial rebuild can leave a stale test binary after a pull that touches package sources.

## License

MIT — see [LICENSE](LICENSE).
