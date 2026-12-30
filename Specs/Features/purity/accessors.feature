Feature: Purity of a computed property
  PurityInferrer judges a computed property's getter as it does a function's body, so that a consumer can tell whether
  reading the property is safe: a byte count worked out from two constants is as pure as they are. A property with
  anything besides a getter is refuted, since it isn't only worked out from other values.

  It answers for the getter's own code. Whether the properties it reads can change is for the consumer to find out, as
  that takes the whole type. There is no "pure but partial" for a property: one whose getter throws is refuted.

  The tables list each property that has accessors, and each subscript, which is named subscript. A stored property
  without any isn't asked about. Every scenario asks a PurityInferrer with no construction facts.

  Rule: A getter is refuted for what would refute a function's body

    Scenario: A value worked out from other properties is pure, however the getter is written
      Given the Swift file:
        """swift
        struct Plan {
            let byteCount: Int
            let chunkSize: Int
            var chunks: Int { (byteCount + chunkSize - 1) / chunkSize }
            var bits: Int { get { byteCount * 8 } }
            static var smallest: Int { 1 }
            subscript(chunk: Int) -> Int { chunk * chunkSize }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict | reason |
        | chunks    | pure    |        |
        | bits      | pure    |        |
        | smallest  | pure    |        |
        | subscript | pure    |        |

    Scenario: A side effect, nondeterminism, a file read and a trap refute, in either form of getter
      Given the Swift file:
        """swift
        struct Session {
            var now: Date { Date() }
            var launches: Int { get { UserDefaults.standard.integer(forKey: "launches") } }
            var notes: String? { try? String(contentsOf: url) }
            var user: User { get { signedIn! } }
            subscript(key: String) -> String { print(key); return key }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict | reason                                           |
        | now       | refuted | references the nondeterminism marker `Date`      |
        | launches  | refuted | references the side-effect marker `UserDefaults` |
        | notes     | refuted | reads a file: `String(contentsOf:)`              |
        | user      | refuted | can trap: a force unwrap (`!`)                   |
        | subscript | refuted | references the side-effect marker `print`        |

    Scenario: A marker outranks a trap written before it
      Given the Swift file:
        """swift
        var name: String { let user = signedIn!; print(user); return user.name }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                    |
        | name     | refuted | references the side-effect marker `print` |

    Scenario: The property's type isn't part of the getter, except where the getter leaves its type out
      A property can be a Date without reading the clock.

      Given the Swift file:
        """swift
        struct Meeting {
            let start: Date
            var end: Date { start.addingTimeInterval(3600) }
            var checked: Date { .now }
            var calendar: Calendar { .current }
            var agenda: Data? { try? .init(contentsOf: url) }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                          |
        | end      | pure    |                                                 |
        | checked  | refuted | references the nondeterminism marker `.now`     |
        | calendar | refuted | references the nondeterminism marker `.current` |
        | agenda   | refuted | reads a file: `Data(contentsOf:)`               |

    # The getter makes a new identifier each time, but the type is written only on the property. The function form is
    # missed too: https://github.com/Joseph-Cursio/SwiftEffectInference/issues/67
    @wip
    Scenario: A getter that is only .init() makes a value of the property's type
      Given the Swift file:
        """swift
        var requestID: UUID { .init() }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict |
        | requestID | refuted |

    Scenario: In a type, a Date in the getter counts even where it only names a type
      With no construction facts, the type around the property isn't known, and it could bring in names of its own.

      Given the Swift file:
        """swift
        var days: Int { let seen: [Date: Int] = [:]; return seen.count }
        struct Log {
            var days: Int { let seen: [Date: Int] = [:]; return seen.count }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                      |
        | days     | pure    |                                             |
        | days     | refuted | references the nondeterminism marker `Date` |

  Rule: A getter that declares throws or async is refuted before its body is read

    A getter has to declare either to use it, so its body isn't searched for them, as a closure's is.

    Scenario: Throws and async, with async named first
      Given the Swift file:
        """swift
        struct Report {
            var title: String { get throws { "Report" } }
            var size: Int { get throws(ReportError) { throw .empty } }
            var author: String { get async { "Ada" } }
            var pages: Int { get async throws { 1 } }
            var body: String { get throws { print("x"); return text! } }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                                |
        | title    | refuted | declares `throws`, so it is not total over its domain |
        | size     | refuted | declares `throws`, so it is not total over its domain |
        | author   | refuted | declares `async`                                      |
        | pages    | refuted | declares `async`                                      |
        | body     | refuted | declares `throws`, so it is not total over its domain |

    Scenario: A getter that swallows or catches the error is pure
      Given the Swift file:
        """swift
        var swallowed: Int? { try? parse("1") }
        var caught: Int { do { return try parse("1") } catch { return 0 } }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict |
        | swallowed | pure    |
        | caught    | pure    |

  Rule: A property with any accessor besides get is refuted, whatever its code does

    A setter makes it a way to change something. An observer means that it is stored. The reason names the first one
    in the file.

    Scenario: A setter and observers
      Given the Swift file:
        """swift
        struct Settings {
            var volume: Int { get { level } set { level = newValue } }
            var balance: Int { set { level = newValue } get { level } }
            var theme: String = "light" { didSet { } }
            var font: String = "serif" { willSet { } didSet { } }
            subscript(key: Int) -> Int { get { key } set { } }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict | reason                                           |
        | volume    | refuted | declares `set`, so it is not a derived value     |
        | balance   | refuted | declares `set`, so it is not a derived value     |
        | theme     | refuted | declares `didSet`, so it is not a derived value  |
        | font      | refuted | declares `willSet`, so it is not a derived value |
        | subscript | refuted | declares `set`, so it is not a derived value     |

    Scenario: The setter outranks what the getter's body does, but not what the getter declares or lacks
      Swift doesn't allow a setter beside a getter that throws, but the library reads the file without compiling it.

      Given the Swift file:
        """swift
        var logged: Int { get { print("x"); return 1 } set { } }
        var forced: Int { get { stored! } set { } }
        var failing: Int { get throws { 1 } set { } }
        protocol Store { var limit: Int { get set } }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                                |
        | logged   | refuted | declares `set`, so it is not a derived value          |
        | forced   | refuted | declares `set`, so it is not a derived value          |
        | failing  | refuted | declares `throws`, so it is not total over its domain |
        | limit    | refuted | has no body to inspect                                |

    Scenario: The accessors that give direct access to storage count as well, reading ones included
      Given the Swift file:
        """swift
        struct Buffer {
            var first: Int { _read { yield storage[0] } }
            var last: Int { get { storage[9] } _modify { yield &storage[9] } }
            var raw: Int { unsafeAddress { pointer } }
            var total: Int { init(initialValue) { sum = initialValue } get { sum } }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                                 |
        | first    | refuted | declares `_read`, so it is not a derived value         |
        | last     | refuted | declares `_modify`, so it is not a derived value       |
        | raw      | refuted | declares `unsafeAddress`, so it is not a derived value |
        | total    | refuted | declares `init`, so it is not a derived value          |

  Rule: A protocol's requirement has no getter to read

    Scenario: A requirement is refuted for its missing body, ahead of what it declares
      Given the Swift file:
        """swift
        protocol Source {
            var count: Int { get }
            var latest: Int { get async throws }
            subscript(index: Int) -> Int { get }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict | reason                 |
        | count     | refuted | has no body to inspect |
        | latest    | refuted | has no body to inspect |
        | subscript | refuted | has no body to inspect |

  Rule: Only the getter's own code is read

    Scenario: What the getter reads isn't followed, not even in the same type
      isLate reads the clock, through now. A consumer has to know that now is refuted.

      Given the Swift file:
        """swift
        struct Chore {
            let due: Date
            var now: Date { Date() }
            var isLate: Bool { now > due }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                      |
        | now      | refuted | references the nondeterminism marker `Date` |
        | isLate   | pure    |                                             |

    # Should a change be refuted, or reported in another way? The README says that it isn't looked at.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125
    @undecided
    Scenario: Changing or reading state isn't refuted, as in a function
      Given the Swift file:
        """swift
        struct Counter {
            var count = 0
            var current: Int { count }
            var next: Int { mutating get { count += 1; return count } }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict |
        | current  | pure    |
        | next     | pure    |

    Scenario: A marker in a local property counts for the property around it
      The local property is also judged on its own.

      Given the Swift file:
        """swift
        var outer: Int { var inner: Int { print("x"); return 1 }; return inner }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                    |
        | outer    | refuted | references the side-effect marker `print` |
        | inner    | refuted | references the side-effect marker `print` |

    # A function with this default is refuted for it. A subscript's isn't seen, as only the code in the braces is
    # read. Should it be, or is it the consumer's to check? This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/72
    @undecided
    Scenario: A subscript's default value isn't read
      Given the Swift file:
        """swift
        struct Deck {
            subscript(index: Int = Int.random(in: 0..<52)) -> Int { cards[index] }
        }
        """
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property  | verdict |
        | subscript | pure    |
