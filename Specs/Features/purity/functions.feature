Feature: Purity of a function
  PurityInferrer decides whether a function is pure: no side effect, the same answer for the same inputs, and an
  answer for every input. It can't prove a function pure, only fail to refute it, so it looks for reasons a function
  isn't, and reports the first one it finds. Its verdict is pure, pure but partial (the function throws, so it has no
  answer for some inputs, but is deterministic where it has one) or refuted.

  The reason column is why a function is refuted. The whole-domain reason column answers the stricter question that
  isPure and inferredEffect(for:) ask: is it pure for every input? A function that throws never is.

  Every scenario asks a PurityInferrer with no construction facts. markers.feature says which tokens count as side
  effects or nondeterminism; this one uses mostly print, Date and UUID. What construction facts add is in
  construction.feature.

  Rule: A function with no side effect, no nondeterminism and nothing that can trap is pure

    Scenario: Arithmetic is pure
      Given the Swift file:
        """swift
        func add(_ lhs: Int, _ rhs: Int) -> Int { lhs + rhs }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason | whole-domain reason |
        | add      | pure    |        |                     |

    Scenario: Attributes, generics, an empty body and a Never return change nothing
      Given the Swift file:
        """swift
        @MainActor func mainActor() -> Int { 1 }
        func generic<T: Comparable>(_ a: T, _ b: T) -> T { max(a, b) }
        func empty() {}
        func spin() -> Never { while true {} }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict |
        | mainActor | pure    |
        | generic   | pure    |
        | empty     | pure    |
        | spin      | pure    |

  Rule: A function that throws only errors it raises itself is pure but partial

    A throwing function with no try anywhere in its body throws only its own errors. That is all that "its own"
    means: whether it ever throws, and where the error value comes from, play no part.

    Scenario: A throw and no try
      Given the Swift file:
        """swift
        func parse(_ text: String) throws -> Int {
            guard let value = Int(text) else { throw ParseError.bad }
            return value
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict          | reason | whole-domain reason                                   |
        | parse    | pure but partial |        | declares `throws`, so it is not total over its domain |

    Scenario: Throws that never throws, rethrows, typed throws, and an error from a call
      Given the Swift file:
        """swift
        func decorate(_ text: String) throws -> String { text + "!" }
        func apply(_ body: (Int) throws -> Int) rethrows -> Int { 1 }
        func typed(_ text: String) throws(ParseError) -> Int {
            guard let value = Int(text) else { throw .bad }
            return value
        }
        func fail(_ code: Int) throws -> Int { throw makeError(code) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict          | reason | whole-domain reason                                   |
        | decorate | pure but partial |        | declares `throws`, so it is not total over its domain |
        | apply    | pure but partial |        | declares `throws`, so it is not total over its domain |
        | typed    | pure but partial |        | declares `throws`, so it is not total over its domain |
        | fail     | pure but partial |        | declares `throws`, so it is not total over its domain |

    Scenario: A throwing function is refuted for what its body does, and the whole-domain question names throws
      Given the Swift file:
        """swift
        func stamped(_ x: Int) throws -> Int { print(x); return x }
        func stampError() throws -> Int { throw StampError(at: Date()) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function   | verdict | reason                                      | whole-domain reason                                   |
        | stamped    | refuted | references the side-effect marker `print`   | declares `throws`, so it is not total over its domain |
        | stampError | refuted | references the nondeterminism marker `Date` | declares `throws`, so it is not total over its domain |

  Rule: In a throwing function, any try refutes

    A try passes on an error from a callee, and what else that callee does is out of sight.

    Scenario: A try in a throwing function
      Given the Swift file:
        """swift
        func run(_ command: Command) throws -> Int {
            try command.execute()
        }
        func apply(_ body: (Int) throws -> Int) rethrows -> Int { try body(1) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                      | whole-domain reason                                   |
        | run      | refuted | propagates an error out of a callee (`try`) | declares `throws`, so it is not total over its domain |
        | apply    | refuted | propagates an error out of a callee (`try`) | declares `throws`, so it is not total over its domain |

    # The reason says the error propagates, but here none can: try? and the catch-all swallow it. The docs define the
    # refuter as any try in a throwing function, so this is what they say; whether a swallowed error should leave the
    # function pure but partial is an open question. https://github.com/Joseph-Cursio/SwiftEffectInference/issues/140
    @undecided
    Scenario: A try whose error is swallowed still refutes a throwing function
      Given the Swift file:
        """swift
        func swallows() throws -> Int? { try? parse("1") }
        func catches() throws -> Int { do { return try parse("1") } catch { return 0 } }
        func inClosure(_ texts: [String]) throws -> [Int] { texts.compactMap { try? parse($0) } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict | reason                                      |
        | swallows  | refuted | propagates an error out of a callee (`try`) |
        | catches   | refuted | propagates an error out of a callee (`try`) |
        | inClosure | refuted | propagates an error out of a callee (`try`) |

    Scenario: A function that doesn't throw may swallow a try
      Given the Swift file:
        """swift
        func swallow() -> Int? { try? parse("1") }
        func recover() -> Int { do { return try parse("1") } catch { return 0 } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason | whole-domain reason |
        | swallow  | pure    |        |                     |
        | recover  | pure    |        |                     |

  Rule: An async function, and a function with no body, are refuted before their body is read

    An async function awaits some effect, and unlike throws there are no inputs on which it is pure. A protocol's
    requirement has no body to read, and that comes first.

    Scenario: Async refutes, with throws, and ahead of anything in the body
      Given the Swift file:
        """swift
        func fetch(_ id: Int) async -> Int { id }
        func fetchOrFail(_ id: Int) async throws -> Int { id }
        func fetchAndLog(_ id: Int) async -> Int { print(id); return id }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason           | whole-domain reason |
        | fetch       | refuted | declares `async` | declares `async`    |
        | fetchOrFail | refuted | declares `async` | declares `async`    |
        | fetchAndLog | refuted | declares `async` | declares `async`    |

    Scenario: A protocol requirement has no body, whatever its signature
      Given the Swift file:
        """swift
        protocol Store {
            func count(_ key: Int) -> Int
            func load() async throws -> Int
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                 | whole-domain reason    |
        | count    | refuted | has no body to inspect | has no body to inspect |
        | load     | refuted | has no body to inspect | has no body to inspect |

  Rule: Only the first reason found is reported, in a fixed order

    The order: no body, async, then the body's markers, then what in the body can trap, then the default values, then
    a try in a throwing function. The whole-domain question puts throws right after async. Among the markers, a token
    such as print or Date anywhere in the body comes before a file read or a source only the classifier knows, such as
    DispatchTime.now(). Among tokens, and among traps, the first in the file wins.

    Scenario: A marker outranks a trap written before it
      Given the Swift file:
        """swift
        func unwrapThenLog(_ x: Int?) -> Int { let y = x!; print(y); return y }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function      | verdict | reason                                    |
        | unwrapThenLog | refuted | references the side-effect marker `print` |

    Scenario: Of two markers, or two traps, the first in the file wins
      Given the Swift file:
        """swift
        func idThenLog() -> String { let id = UUID(); print(id); return "" }
        func logThenID() -> String { print(1); return UUID().uuidString }
        func checkThenUnwrap(_ x: Int?) -> Int {
            precondition(x != nil)
            return x!
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function        | verdict | reason                                      |
        | idThenLog       | refuted | references the nondeterminism marker `UUID` |
        | logThenID       | refuted | references the side-effect marker `print`   |
        | checkThenUnwrap | refuted | can trap: `precondition`                    |

    Scenario: A token outranks a file read, or a clock the classifier knows, written before it
      Given the Swift file:
        """swift
        func readThenLog(_ url: URL) -> String { let text = (try? String(contentsOf: url)) ?? ""; print(text); return text }
        func clockThenLog() -> Int { let start = DispatchTime.now(); print(start); return 1 }
        func readOnly(_ url: URL) -> String { (try? String(contentsOf: url)) ?? "" }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function     | verdict | reason                                    |
        | readThenLog  | refuted | references the side-effect marker `print` |
        | clockThenLog | refuted | references the side-effect marker `print` |
        | readOnly     | refuted | reads a file: `String(contentsOf:)`       |

    Scenario: The body outranks a default value written before it
      Given the Swift file:
        """swift
        func logs(now: Date = Date()) -> Int { print(1); return 1 }
        func unwraps(_ x: Int?, now: Date = Date()) -> Int { x! }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                    |
        | logs     | refuted | references the side-effect marker `print` |
        | unwraps  | refuted | can trap: a force unwrap (`!`)            |

    Scenario: A trap outranks a try, so try! is a trap even in a throwing function
      Given the Swift file:
        """swift
        func unwraps(_ x: Int?) throws -> Int { x! }
        func forces() throws -> Int { try! parse("1") }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                         | whole-domain reason                                   |
        | unwraps  | refuted | can trap: a force unwrap (`!`) | declares `throws`, so it is not total over its domain |
        | forces   | refuted | can trap: a `try!`             | declares `throws`, so it is not total over its domain |

  Rule: A function that can trap is refuted, as it has no answer for some inputs

    The traps are a force unwrap, try!, a forced cast, and calls to five functions by these names: fatalError,
    precondition, preconditionFailure, assert and assertionFailure, with or without Swift. in front. They count
    wherever they are in the body. No other way to stop or trap is looked for.

    Scenario Outline: <trap> can trap
      Given the Swift file:
        """swift
        <function>
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason   |
        | f        | refuted | <reason> |

      Examples:
        | trap                | function                                                  | reason                          |
        | A force unwrap      | func f(_ x: Int?) -> Int { x! }                           | can trap: a force unwrap (`!`)  |
        | try!                | func f() -> Int { try! parse("1") }                       | can trap: a `try!`              |
        | A forced cast       | func f(_ x: Any) -> Int { x as! Int }                     | can trap: a forced cast (`as!`) |
        | fatalError          | func f() -> Int { fatalError("no") }                      | can trap: `fatalError`          |
        | precondition        | func f(_ x: Int) -> Int { precondition(x > 0); return x } | can trap: `precondition`        |
        | preconditionFailure | func f() -> Int { preconditionFailure("no") }             | can trap: `preconditionFailure` |
        | assert              | func f(_ x: Int) -> Int { assert(x > 0); return x }       | can trap: `assert`              |
        | assertionFailure    | func f() -> Int { assertionFailure("no"); return 0 }      | can trap: `assertionFailure`    |
        | Swift.fatalError    | func f() -> Int { Swift.fatalError("no") }                | can trap: `fatalError`          |

    Scenario: A trap counts in a closure, in code that can't run, and in a debug-only block
      Given the Swift file:
        """swift
        func unwrapAll(_ values: [Int?]) -> [Int] { values.map { $0! } }
        func unreachable(_ x: Int) -> Int { if false { fatalError() }; return x }
        func debugOnly(_ x: Int) -> Int {
            #if DEBUG
            assert(x > 0)
            #endif
            return x
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                         |
        | unwrapAll   | refuted | can trap: a force unwrap (`!`) |
        | unreachable | refuted | can trap: `fatalError`         |
        | debugOnly   | refuted | can trap: `assert`             |

    Scenario: What only looks like a trap
      Given the Swift file:
        """swift
        func not(_ flag: Bool) -> Bool { !flag }
        func differ(_ a: Int, _ b: Int) -> Bool { a != b }
        func cast(_ x: Any) -> Int { (x as? Int) ?? 0 }
        func implicitlyUnwrapped(_ x: Int) -> Int { let y: Int! = x; return y }
        func named() -> () -> Never { fatalError }
        func method(_ log: Checker, _ x: Int) -> Int { log.precondition(x > 0); return x }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function            | verdict |
        | not                 | pure    |
        | differ              | pure    |
        | cast                | pure    |
        | implicitlyUnwrapped | pure    |
        | named               | pure    |
        | method              | pure    |

    Scenario: What can stop a program but isn't on the list stays pure
      The text alone can't tell a division that traps from a floating-point one, or an array's subscript from a
      dictionary's, and a project may have its own exit or abort.

      Given the Swift file:
        """swift
        func exits(_ x: Int) -> Int { if x < 0 { exit(1) }; return x }
        func aborts(_ x: Int) -> Int { if x < 0 { abort() }; return x }
        func onMain() -> Int { dispatchPrecondition(condition: .onQueue(.main)); return 1 }
        func divide(_ x: Int, _ y: Int) -> Int { x / y }
        func first(_ values: [Int]) -> Int { values[0] }
        func overflow(_ x: Int) -> Int { x + Int.max }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | exits    | pure    |
        | aborts   | pure    |
        | onMain   | pure    |
        | divide   | pure    |
        | first    | pure    |
        | overflow | pure    |

  Rule: A default value runs on every call that leaves it out, so it is judged as part of the function

    Scenario: A default that reads the clock, or the file system, refutes, naming the parameter
      The name is the one the function's body uses: its second name, when it has two.

      Given the Swift file:
        """swift
        func bridges(_ items: [Int], now: Date = Date()) -> Int { 0 }
        func resolve(relativeTo root: String = FileManager.default.currentDirectoryPath) -> String { root }
        func echo(_ x: Date = Date()) -> Date { x }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                      |
        | bridges  | refuted | the default value of `now` references the nondeterminism marker `Date`      |
        | resolve  | refuted | the default value of `root` references the side-effect marker `FileManager` |
        | echo     | refuted | the default value of `x` references the nondeterminism marker `Date`        |

    Scenario: The first refuting default is reported, and one that can trap is a trap
      Given the Swift file:
        """swift
        func twoDefaults(a: Int = Int.random(in: 0..<3), b: Date = Date()) -> Int { a }
        func called(x: Int = { print(1); return 1 }()) -> Int { x }
        func head(_ values: [Int], first: Int = [1].first!) -> Int { first }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                                                 |
        | twoDefaults | refuted | the default value of `a` references the nondeterminism marker `random` |
        | called      | refuted | the default value of `x` references the side-effect marker `print`     |
        | head        | refuted | the default value of `first` can trap: a force unwrap (`!`)            |

    Scenario: A default written as .init() or .current is read through the parameter's type, and .now is a marker of its own
      Given the Swift file:
        """swift
        func made(_ id: Int, at moment: Date = .init()) -> Int { id }
        func dated(calendar: Calendar = .current) -> Int { 1 }
        func stamped(_ id: Int, at moment: Date = .now) -> Int { id }
        func counted(_ id: Int, at moment: Int = .now) -> Int { id }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                  |
        | made     | refuted | the default value of `moment` references the nondeterminism marker `Date`               |
        | dated    | refuted | the default value of `calendar` references the nondeterminism marker `Calendar.current` |
        | stamped  | refuted | the default value of `moment` references the nondeterminism marker `.now`               |
        | counted  | refuted | the default value of `moment` references the nondeterminism marker `.now`               |

    Scenario: An impure default refutes a throwing function, ahead of its try
      Given the Swift file:
        """swift
        func decode(_ text: String, now: Date = Date()) throws -> Int { try parse(text) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                 | whole-domain reason                                   |
        | decode   | refuted | the default value of `now` references the nondeterminism marker `Date` | declares `throws`, so it is not total over its domain |

    Scenario: Defaults that name no marker, and a Date taken as a parameter, are pure
      Taking a Date as a parameter is how a function stays pure while working with the time: the caller reads the
      clock.

      Given the Swift file:
        """swift
        func pad(_ text: String, width: Int = 8, filler: Character = " ") -> String { text }
        func since(start: Date = Self.epoch) -> Int { 1 }
        func computed(x: Int = computeDefault()) -> Int { x }
        func shifted(_ base: Date, by seconds: Double) -> Date { base }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason |
        | pad      | pure    |        |
        | since    | pure    |        |
        | computed | pure    |        |
        | shifted  | pure    |        |

  Rule: With no construction facts, only the function's own text is read

    The oracle doesn't follow calls, and it looks for I/O, nondeterminism and traps, not for changes to state. A
    consumer that needs more takes the meet with its own refuter. Construction facts let it see what constructing one
    of the package's types runs, and are for a feature of their own.

    Scenario: A call to another function isn't followed
      Given the Swift file:
        """swift
        func callsUnknown(_ x: Int) -> Int { undefinedThing(x) }
        func callsLog() -> Int { log(); return 1 }
        func log() { print("x") }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function     | verdict | reason                                    |
        | callsUnknown | pure    |                                           |
        | callsLog     | pure    |                                           |
        | log          | refuted | references the side-effect marker `print` |

    # Should a change be refuted, or reported in another way? The README says that it isn't looked at.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125
    @undecided
    Scenario: Changing or reading state isn't refuted
      A function that does this isn't a function of its inputs alone. Ruling that out is left to the consumer.

      Given the Swift file:
        """swift
        var counter = 0
        let limit = 10
        func bumpGlobal() -> Int { counter += 1; return counter }
        func readGlobalVar() -> Int { counter }
        func readGlobalLet() -> Int { limit * 2 }
        func bump(_ x: inout Int) { x += 1 }
        func sum(_ values: [Int]) -> Int { var total = 0; for value in values { total += value }; return total }
        final class Counter { var count = 0; func increment() { count += 1 } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function      | verdict |
        | bumpGlobal    | pure    |
        | readGlobalVar | pure    |
        | readGlobalLet | pure    |
        | bump          | pure    |
        | sum           | pure    |
        | increment     | pure    |

    Scenario: Starting a Task isn't seen, but DispatchQueue is a marker
      Given the Swift file:
        """swift
        func spawns() { Task { await work() } }
        func dispatches() { DispatchQueue.main.async { } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function   | verdict | reason                                            |
        | spawns     | pure    |                                                   |
        | dispatches | refuted | references the side-effect marker `DispatchQueue` |

    Scenario: A marker anywhere in the body counts, in a nested function or a closure never called
      The nested function is also judged on its own, and has a row of its own.

      Given the Swift file:
        """swift
        func outer() -> Int { func log() { print("x") }; return 1 }
        func neverCalled() -> Int { let closure = { print("x") }; _ = closure; return 1 }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                    |
        | outer       | refuted | references the side-effect marker `print` |
        | log         | refuted | references the side-effect marker `print` |
        | neverCalled | refuted | references the side-effect marker `print` |

    Scenario: A marker is matched as a name, so a local or member of that name counts, and a string or comment doesn't
      Given the Swift file:
        """swift
        func localNamedRandom() -> Int { let random = 4; return random }
        func parameterNamedPrint(print: Bool) -> Bool { print }
        func memberPrint(_ logger: Logger) { logger.print("x") }
        func label() -> String { "print" }
        func commented() -> Int {
            // print("x")
            return 1
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function            | verdict | reason                                        |
        | localNamedRandom    | refuted | references the nondeterminism marker `random` |
        | parameterNamedPrint | refuted | references the side-effect marker `print`     |
        | memberPrint         | refuted | references the side-effect marker `print`     |
        | label               | pure    |                                               |
        | commented           | pure    |                                               |

    Scenario: A name in backticks is the same name, so a marker or trap written in them still counts
      Given the Swift file:
        """swift
        func printsInBackticks() { `print`("x") }
        func clockInBackticks() -> Date { `Date`() }
        func nowInBackticks(_ date: Date) -> Bool { date < .`now` }
        func trapInBackticks() -> Int { `fatalError`("no") }
        func labelInBackticks() -> String { "`print`" }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function          | verdict | reason                                      |
        | printsInBackticks | refuted | references the side-effect marker `print`   |
        | clockInBackticks  | refuted | references the nondeterminism marker `Date` |
        | nowInBackticks    | refuted | references the nondeterminism marker `.now` |
        | trapInBackticks   | refuted | can trap: `fatalError`                      |
        | labelInBackticks  | pure    |                                             |

    Scenario: A file read is the same read with its module or .init written out
      The label alone isn't a read: append(contentsOf:) has it too. The type in front decides, so a type of another
      module or a nested one that only shares the name doesn't count.

      Given the Swift file:
        """swift
        func bare(_ url: URL) -> Data? { try? Data(contentsOf: url) }
        func foundation(_ url: URL) -> Data? { try? Foundation.Data(contentsOf: url) }
        func swift(_ url: URL) -> String? { try? Swift.String(contentsOf: url) }
        func initializer(_ url: URL) -> String? { try? String.init(contentsOf: url) }
        func otherType(_ blob: Blob) -> Other.Data { Other.Data(contentsOf: blob) }
        func append(_ a: [Int], _ b: [Int]) -> [Int] { var all = a; all.append(contentsOf: b); return all }
        func insert(_ a: [Int], _ b: [Int]) -> [Int] { var all = a; all.insert(contentsOf: b, at: 0); return all }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                              |
        | bare        | refuted | reads a file: `Data(contentsOf:)`   |
        | foundation  | refuted | reads a file: `Data(contentsOf:)`   |
        | swift       | refuted | reads a file: `String(contentsOf:)` |
        | initializer | refuted | reads a file: `String(contentsOf:)` |
        | otherType   | pure    |                                     |
        | append      | pure    |                                     |
        | insert      | pure    |                                     |

    Scenario: A file read counts when it names no type or is passed as a function
      An implicit .init is the type its context declares. Where the syntax declares none, as for a call's argument, it
      isn't taken for a read, because another type may have the same label.

      Given the Swift file:
        """swift
        func result(_ url: URL) -> Data? { try? .init(contentsOf: url) }
        func binding(_ url: URL) -> Data? { let data: Data? = try? .init(contentsOf: url); return data }
        func fallback(_ url: URL) -> Data { (try? .init(contentsOf: url)) ?? Data() }
        func passed(_ urls: [URL]) -> [String]? { try? urls.map(String.init(contentsOf:)) }
        func image(_ url: URL) -> NSImage? { NSImage(contentsOf: url) }
        func otherResult(_ blob: Blob) -> Buffer { .init(contentsOf: blob) }
        func otherPassed(_ blobs: [Blob]) -> [Buffer] { blobs.map(Buffer.init(contentsOf:)) }
        func argument(_ url: URL) -> Int { count(try? .init(contentsOf: url)) }
        func parser(_ url: URL) -> XMLParser? { XMLParser(contentsOf: url) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                               |
        | result      | refuted | reads a file: `Data(contentsOf:)`    |
        | binding     | refuted | reads a file: `Data(contentsOf:)`    |
        | fallback    | refuted | reads a file: `Data(contentsOf:)`    |
        | passed      | refuted | reads a file: `String(contentsOf:)`  |
        | image       | refuted | reads a file: `NSImage(contentsOf:)` |
        | otherResult | pure    |                                      |
        | otherPassed | pure    |                                      |
        | argument    | pure    |                                      |
        | parser      | pure    |                                      |

    Scenario: A clock, an identity or a setting is the same read with its module or .init written out
      The reason leaves the module out. Behind any other base, the name is another type's or function's.

      Given the Swift file:
        """swift
        func bare() -> Job { Job(ContinuousClock()) }
        func module() -> Job { Job(Swift.ContinuousClock()) }
        func initializer() -> Job { Job(ContinuousClock.init()) }
        func uptime() -> UInt64 { Dispatch.DispatchTime.now().uptimeNanoseconds }
        func ticks() -> UInt64 { Darwin.mach_absolute_time() }
        func language() -> String { Foundation.Locale.current.identifier }
        func weekday() -> Int { Foundation.Calendar.current.firstWeekday }
        func fresh() -> String { Foundation.NSUUID().uuidString }
        func byDefault(locale: Foundation.Locale = .current) -> String { locale.identifier }
        func otherType() -> String { Other.Locale.current.identifier }
        func method(_ host: Host) -> UInt64 { host.mach_absolute_time() }
        func handedIn(_ clock: ContinuousClock) -> ContinuousClock.Instant { clock.now }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict | reason                                                                        |
        | bare        | refuted | reads an ambient clock: `ContinuousClock()`                                   |
        | module      | refuted | reads an ambient clock: `ContinuousClock()`                                   |
        | initializer | refuted | reads an ambient clock: `ContinuousClock()`                                   |
        | uptime      | refuted | reads a monotonic clock: `DispatchTime.now`                                   |
        | ticks       | refuted | reads a monotonic clock: `mach_absolute_time()`                               |
        | language    | refuted | reads the ambient environment: `Locale.current`                               |
        | weekday     | refuted | references the nondeterminism marker `Calendar.current`                       |
        | fresh       | refuted | references the nondeterminism marker `NSUUID()`                               |
        | byDefault   | refuted | the default value of `locale` reads the ambient environment: `Locale.current` |
        | otherType   | pure    |                                                                               |
        | method      | pure    |                                                                               |
        | handedIn    | pure    |                                                                               |

    Scenario: A base-less .current in a body reads the settings, whatever type it is
      A default's .current is read with the parameter's type, as the scenarios about defaults show. In a body, the type
      is often written nowhere, as in an assignment or an argument, so any .current refutes. A case pattern matches an
      enum's case.

      Given the Swift file:
        """swift
        func calendar() -> Calendar { .current }
        func same(_ a: Date, _ b: Date) -> Bool { let cal: Calendar = .current; return cal.isDate(a, inSameDayAs: b) }
        func format(_ formatter: NumberFormatter) { formatter.locale = .current }
        func level(_ mode: Mode) -> Int { switch mode { case .current: 1; case .legacy: 0 } }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                          |
        | calendar | refuted | references the nondeterminism marker `.current` |
        | same     | refuted | references the nondeterminism marker `.current` |
        | format   | refuted | references the nondeterminism marker `.current` |
        | level    | pure    |                                                 |
