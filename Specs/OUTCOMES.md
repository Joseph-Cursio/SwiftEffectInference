# Desired outcomes

What the author of a tool that reads Swift code should be able to do with this library, the features that serve each outcome, and what is missing. **Two answers matter most, and neither can be trusted by itself yet. About half of the functions it calls pure really are. And a function that charges a card can be called safe to run twice, once it also writes to a log.**

It is for whoever writes a linter, a test generator or a similar tool. Today that is three tools by the same author: [SwiftProjectLint](https://github.com/Joseph-Cursio/SwiftProjectLint), a linter, [SwiftInferProperties](https://github.com/Joseph-Cursio/SwiftInferProperties), which generates tests, and [SwiftStats](https://github.com/Joseph-Cursio/SwiftStats), which collects figures about a project. The library answers two questions about a function. Is it *pure*: does it only work out a result from what it is given, so that a test can run it thousands of times? And which *effect* does it have: is it safe to run twice, say when a request is sent again?

- To the first it answers *pure*, *pure but partial* (it can throw) or *refuted* (not pure, or it can't tell), with a reason. A tool can first give it *facts about the package*: what runs when each of its types is made, such as a new identifier.
- To the second it gives one of five effects, from the safest: *pure*, *observational* (it only reads or logs), *idempotent* (twice is the same as once), *externally idempotent* (the same, if the caller passes a key) and *non-idempotent*. This page calls the last one *unsafe* and the others *safe*. It can also give no answer. *Following calls* means that a function takes over the effects of the functions it calls.

Each feature is listed once, under the outcome it mainly serves. A *gap* is something the docs promise that no scenario shows. A *mismatch* is something they promise that isn't so. *Not met* means that the library does what its docs say, or they say nothing, and it isn't enough. Most of it was found on 29 December 2026, by using the library as such a tool would and by reading its answers about [real projects](#how-this-was-measured). Issues with a number below 115 were open already, and not all were tried again.

An *effect* rests either on what an author *declared* or on a *guess* from a name, and says which. The verdict "pure" comes only from reading the function's text, and takes no notice of what its author declared.

In some features a large part shows what should happen and doesn't yet: most of [names it doesn't know](Features/purity/library-effects.feature), half of [a value the function made itself](Features/call-sites/local-values.feature), and about a third of [functions that change something](Features/purity/changing-state.feature) and of [reading markers of my own](Features/annotations/scanning.feature). Those scenarios are tagged `@wip`.

**Wrong docs:** the README sends readers to [a design document](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/50) most of whose calls no longer compile. [Thirteen statements](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/143) in the README and in comments in the code are out of date, and so are others about [imports](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/49) and [purity](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/48).

## What to work on next

The most serious first, as judged from this page on 29 December 2026. The order is a suggestion. Items 4 and 5 are wrong answers too, but on the careful side: they cost good candidates and trust, not data, so they come after what keeps people out.

1. **"Pure" doesn't mean safe to run.** A function that saves a file and ignores the error, replaces what was copied or, on an iPhone, opens a web page is called pure, because the library doesn't know those names. A test generator then runs it with made-up values, and that has overwritten a file in a trial. Nor does the verdict look at changes to state, or at what called functions do. The docs say this, but not how to leave such functions out. *The names: small, or medium for number and date formatters, plus counting what each new one refutes in real projects. The recipe for the README: small, and written already. Then a decision:* should the library refute a change to state, or only report it? Issues [131](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/131), [122](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/122), [67](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/67) and [125](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125), with [139](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/139) for what called functions do, outcome 1.
2. **A handler that charges a card can be called safe to run twice.** A call that the library doesn't know is left out of the sum. Beside a log line, the answer becomes "it only logs", and SwiftProjectLint's strict rule, which reports every call whose effect isn't known, then stops reporting it. In a file that uses Fluent, a database library for servers, a `query` that adds a row is called safe too. And one author's `@Idempotent` counts for another type's function of the same name, though no wrong answer from that has been seen in real code yet. *Saying that a call was left out: small, and it changes no answer. `query`: small. The shared annotation: small to medium.* Issues [91](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/91), [127](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127) and [132](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/132), outcomes 2, 3 and 4.
3. **No tool can ask for a version.** There are no tags, so a package that uses this library can't be added by its own version number either. That already happens to SwiftInferProperties: none of its releases since 1.150.0 can be added by version number. The README has no line to install the library, and no example. And it accepts only one exact version, 603.0.2, of swift-syntax, Apple's library for reading Swift, so a tool that needs another can't add it at all. *All small: a tag and a change log, a README section that is drafted in the issue, and a range of swift-syntax versions. One decision:* what does a version promise about answers that change? Issues [137](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/137), [142](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/142) and [130](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/130), outcomes 8 and 9.
4. **One unsafe function marks every function with its name.** All functions with the same name and labels share one effect, whatever type they are in, and so do their callers. When calls are followed, 76% of the functions in swift-collections come out unsafe, among them one whose body is `i - 1`. Without shared names it would be 21%. SwiftStats wrote its own loop to avoid this. *Medium: offer SwiftStats' rule here, as a choice.* Issue [141](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/141), outcome 2.
5. **One ordinary class spoils the facts about a package.** An app with `class AppDelegate: NSObject` that keeps a date, or anything else that refutes, gets functions refuted that never touch it: 42 of the 45 that the facts refute in the game isowords. The reason then names a class that the function has nothing to do with. *Small.* Issue [116](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/116), outcome 1.

## 1. When it says that a function is pure, my tool can run it thousands of times

- **Features:** [functions](Features/purity/functions.feature), [closures](Features/purity/closures.feature), [computed properties](Features/purity/accessors.feature), [the names it knows](Features/purity/markers.feature), [names it doesn't know](Features/purity/library-effects.feature), [functions that change something](Features/purity/changing-state.feature), [making a type](Features/purity/construction.feature), [a whole package](Features/purity/whole-package.feature) and [pure functions that are refuted](Features/purity/over-cautious.feature).
- **Works:** it read all 8,780 functions of eight real projects, each project in under a second once the code was parsed. In two apps it found identifiers that are made far from the function, such as by a type inside a type.
- **Mismatches:**
  - saving a file with `try?`, copying to the clipboard, opening a page with `UIApplication` and starting a timer [are judged pure](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/131), though the docs say that a doubt refutes. So is writing to [a logger that is kept in a property](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/123).
  - reading the clock, the settings or a file is missed [in some spellings](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/67).
  - with facts about a package, a class like [`AppDelegate`](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/116), [a private type](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/121) in another file or [a type of the same name](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/74) in the same file gets functions refuted that can't build it.
- **Not met:**
  - a function that [changes state](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125) is judged pure. The docs say so, but not how a tool should leave such functions out. In one hand check, 72 of the 101 that return a value were pure, and 4 of the 59 that don't.
  - an answer that depends on [the user's language](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/122), or on [the order of a dictionary or a set](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/69), is judged pure.
  - making an identifier [by building a type in some ways](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/68) isn't seen, and neither is a closure that changes a captured object [through a local name for it](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/109). The docs list both.
  - an initializer [can't be asked about](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/143). A first tool had to skip 69 in swift-algorithms.
  - no answer says that a function [and everything it calls](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/139) is pure, unless the author annotated what it calls.
- **Open questions:** should [`assert`, `precondition` and any `try`](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/140) refute? They are the first reason for 61% of the 3,305 functions refuted in the eight projects. Should [a date made from a number](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/126), or [a hash value](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/69)? Should a subscript's [default values](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/72) count?
- **Met when:** of 100 functions picked at random from those that a tool lists after following the docs, at least 95 can be run many times without harm, and give the same answer each time. Today 76 of 160 verdicts were right in one hand check, and 24 of 40 in another.

## 2. I can tell whether something is safe to run twice, though nobody wrote it down

- **Features:** [the five effects](Features/lattice.feature), and [whole request handlers](Features/retrying-handlers.feature), from which the rest is easiest to understand:

  | About | Features |
  | --- | --- |
  | One call | [its name](Features/call-sites/names.feature), [standard collections](Features/call-sites/collections.feature), [frameworks](Features/call-sites/frameworks.feature), [a value the function made itself](Features/call-sites/local-values.feature), [unsafe calls that are missed](Features/call-sites/unsafe-calls-missed.feature) |
  | A function | [which calls count](Features/bodies/calls.feature), [what they add up to](Features/bodies/combining.feature), [following them](Features/bodies/following.feature), [functions of the same name](Features/bodies/shared-names.feature) |

- **Works:** seven handlers in isowords that send or store something were all recognised. An unsafe call that it recognises is never outweighed by a safe one, and every guess is marked as one.
- **Mismatches:**
  - in a file that uses Fluent, [`query` on a plain connection](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127) counts as a safe read, whatever it sends.
  - with calls followed, a guess from a function's name [isn't replaced](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/87) by what its body shows.
  - a function gets the effects of [a type declared inside it](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/90), and code elsewhere those of [a closure in a getter](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/89).
- **Not met:**
  - a call that nothing is known about [is left out](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/91), so a handler that also logs or reads its request comes out as safe. Of 13 unsafe handlers written for this, 7 did.
  - in a file that imports [only a Fluent database driver](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/118), `save` and `delete` aren't recognised.
  - [`charge`, `transfer`, `withdraw`](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127) and SQL sent as text aren't recognised.
  - one unsafe function [marks all with its name and labels](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/141).
  - filling [a local `Data`, `URL` or struct](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/133) counts as unsafe, and so does setting up [a POST route on a group](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/120) in Vapor.
  - a function that is [passed on by its name](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/128) isn't followed.
- **Open questions:** which [closures that run later](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93) should be left out? Mailing everyone in a task group counts for nothing today. Should a function [inside another one](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/100) be found from other files?
- **Met when:** in a server project without annotations, none of the handlers that it calls safe sends, charges or stores anything twice, and at least 9 in 10 of the functions that it calls unsafe really are. The server of isowords fails the first half: the function that all requests go through [comes out as safe](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/128), though it leads to handlers that store something. How often this happens wasn't measured. In one hand check of 20 functions called unsafe, 11 were, 8 weren't and 1 was unclear.

## 3. What authors say about their own functions is found, and counts before any guess

- **Features:** [in a doc comment](Features/annotations/doc-comments.feature), [in an attribute](Features/annotations/attributes.feature), [claims that aren't effects](Features/annotations/other-claims.feature), [mistakes in an annotation](Features/annotations/mistakes.feature), [finding the function behind a call](Features/symbol-table.feature) and [using declared effects only](Features/bodies/without-guessing.feature).
- **Works:** all five effects were read in both forms, and followed through three functions that declare nothing. Without guesses, none of the 8,780 functions in the real projects got an effect, so no guess passes for an author's word.
- **Mismatches:**
  - one type's `@Idempotent` makes another type's function of the same name [count as declared](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/132), even if it sends mail. The same goes for `@Pure`.
  - if two authors disagree about a name, a third function's body [can still give an answer](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/43), where the docs promise none.
- **Not met:** a [misspelled annotation](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/117) is dropped without a word, and a function that its author called unsafe can then come out as safe. A tool can find most of them itself, and a feature shows how.
- **Open questions:** what if two annotations on one function [disagree](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/79), and should a function be judged that its author [called unknown](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/94)?
- **Met when:** an author annotates ten functions, and every call to them, and to nothing else, gets the declared effect.

## 4. I find out when an author's claim is contradicted by the code

- **Features:** [clocks that a function reads on its own](Features/clock-determinism.feature).
- **Works:** for the claim `@ClockDeterministic`, that a function's result doesn't depend on a clock of its own, it finds a read that contradicts it, except in [some spellings](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/67). For `@Idempotent`, a tool can ask about each call in the function. SwiftProjectLint does, and reports a function marked idempotent that calls `send`.
- **Not met:** the library checks no claim but the clock one by itself. For `@Pure`, a tool can ask for the verdict as well, as [one scenario](Features/where-the-answers-differ.feature) shows. For `@Idempotent`, the table of effects [doesn't keep what the body shows](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/132), so each tool has to go through the calls itself.
- **Open question:** should [a default value that reads the clock](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/108) contradict the claim?
- **Met when:** an author marks a function wrongly as pure, idempotent or free of clocks, and any tool can report it without going through the body itself.

## 5. I can tell my own users why, where, and what to change

- **Features:** [reasons that a tool can show](Features/explaining-answers.feature) and [what a closure writes to](Features/purity/captured-writes.feature).
- **Works:** a refusal always has a reason that names what was found. Changing that is enough, or brings up the next reason, except where [the wrong class is blamed](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/116). SwiftProjectLint already shows its users the reasons for guessed effects.
- **Mismatch:** for `Date()`, `UUID()` and `random`, the reason says ["references the nondeterminism marker"](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/135), where the docs promise words such as "reads the clock".
- **Not met:**
  - most reasons [have no position](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/129), among them those for `print`, `Date()` and a `try`, so a tool can point only at the function.
  - the reason is [the first one found](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/140), not the one that matters most. In a hand check of 20 refused functions, 10 deserved it for another reason, such as one that runs SQL and is refused for its `try`.
  - an effect worked out from a body [doesn't say which call it came from](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/134).
  - with two server frameworks imported, one reason [changes from run to run](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/83).
- **Met when:** someone who has never heard of this library reads a message made from its reason, goes to the line, and fixes it without asking. Not measured.

## 6. My tool can have rules and markers of its own, without reading Swift from scratch

- **Features:** [reading markers of my own](Features/annotations/scanning.feature), [where a function gets the time or chance](Features/nondeterminism-sources.feature) and [closures that run on their own](Features/bodies/closures-on-their-own.feature).
- **Works:** `NondeterminismSources` gives the kind and the exact line, and tells `Date()` from a date made from a number. `EscapingClosurePolicy` lets a tool stop at the same closures as the library.
- **Mismatch:** the lines of a doc comment come back [with their `///`, and some twice](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/45), though the docs say otherwise.
- **Not met:**
  - a tool can't [add names to the purity lists](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/136), or read them, so one keeps a copy.
  - `shuffle()`, `Calendar.current` and `ProcessInfo` [aren't found as sources](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/119), though they refute.
- **Open question:** should a marker [need a space after it](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/110)?
- **Met when:** a new rule about a team's own marker or function name takes a page of code, and none of it reads comments or lists of names.

## 7. I can check a whole package quickly, and I know if the check didn't finish

- **Features:** [running out of time](Features/bodies/time-limit.feature).
- **Works:** following effects through a real project took between 0.1 and 5 seconds. The limit is 30 seconds. One run on a very busy machine took 31, when the tool looked up the imports for each call.
- **Not met:**
  - following effects [stops at its time limit, or after five more rounds, without a sign](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/66). The answers so far can be safer than the real ones.
  - a tool that looks up a file's imports for each call, which is the easy way, [takes 40 times as long](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/124) on one project.
  - building the facts about a package [didn't finish in two minutes](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/34) for about 4,000 files of the Swift compiler's tests.
  - the depth of a recursive function [depends on how many rounds ran](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/92).
- **Met when:** for every answer, a tool can tell whether the check had finished.

## 8. Tools that use it agree with each other, and an upgrade doesn't surprise me

- **Features:** [two answers about one function](Features/where-the-answers-differ.feature), which shows where the library's own two answers part.
- **Works:** an upgrade changes few verdicts about purity. Between the commit that SwiftStats uses and today's, 12 of 12,978 functions went from pure to refuted, each for a good reason, and none the other way. When a new kind of reason is added, a tool that lists them all gets a compile error, not a wrong answer.
- **Mismatch:** the README says that tools which use the same commit [can't disagree about what is pure](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/138). They do, as each adds checks of its own.
- **Not met:** there is [no version and no list of changes](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/137). On 29 December 2026 two of the tools were 26 commits behind and the third 91, so their users don't have the fixes made since. The guesses about effects change more often than the verdicts, and nothing lists those changes: of 590 functions with a guessed effect, 239 lost at least one of the reasons for it, mostly false alarms about filling a local array. Going by their code, SwiftProjectLint and SwiftStats would also need small changes before they compile (not tried).
- **Gap:** nothing here can show that the tools agree, as the scenarios run in this package only.
- **Met when:** a tool's author reads what a new version changes, raises one number, and no answer changes that wasn't announced.

## 9. I can start using it in an afternoon

- **Features:** none. The first steps belong in the README, and [the list of steps](STEPS.md) shows which call answers which question.
- **Works:** once someone has guessed the line that adds it to a package, with `branch: "main"` instead of a version, a first tool takes about 20 lines and builds in 15 seconds. Nothing but swift-syntax comes with it.
- **Not met:**
  - the README has [no install line, no requirements and no example](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/142). A complete section is drafted in the issue.
  - it needs [exactly swift-syntax 603.0.2](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/130), so a tool on another version can't use it, though it builds with 603.0.0 and 604.0.0 too.
- **Met when:** someone who finds the library prints a verdict for each function in a file within an hour, from the README alone. Not measured.

## How this was measured

- **Real projects,** as they were on 29 December 2026: swift-algorithms, swift-collections, Yams, SwiftSoup, vapor, hummingbird, isowords and IceCubesApp, without their tests. One reader judged 40 functions called pure. Another judged 160, from Alamofire, CodeEdit, NetNewsWire, Nuke, swift-argument-parser and three of the first eight. They judged by reading, and ran none. The upgrade in outcome 8 was compared on ten projects: the three tools, their companion library swiftidempotency, Alamofire, GRDB, SwiftFormat, swift-argument-parser, swift-composable-architecture and vapor.
- **The three tools:** their code, and their answers about a small file beside the library's.
- **Small tools and handlers** written for this, some of them deliberately wrong.
- **Where:** on a Mac with Swift 6.4.4, at commit `f1e7063`. Linux wasn't tried.
- **For whoever changes the library:** some of its tests can mislead. One [fails on a busy machine](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/102), and a few [don't reach the code they name](https://github.com/Joseph-Cursio/SwiftEffectInference/issues/51).
- **Not tried:** a tool author from outside.
