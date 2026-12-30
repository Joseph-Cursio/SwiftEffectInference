Feature: Where a function gets something it wasn't given
  A function that reads the time, rolls a die or looks up the user's language can answer differently each time, though
  it is called in the same way. NondeterminismSources tells a tool which expression does that, of which kind it is, and
  where it starts, so that a warning can go on the right line.

  A tool asks it about one expression at a time. In these scenarios that is every call and every member in a function's
  body, and the table has the first one that is a source. PurityInferrer goes by names instead, and refutes more.

  Rule: Each source has a kind, so a tool can choose which ones to report

    Scenario: The time, a clock of its own, and a pause
      "wall clock" is the time of day. A "monotonic clock" only counts up, for measuring how long something takes. A
      function that makes a clock, or pauses on the system's, has chosen a clock that its caller can't replace.

      Given the Swift file:
        """swift
        func orderedAt() -> Date { Date() }
        func openedAt() -> Date { Date.now }
        func pickUpTime() -> Date { Date(timeIntervalSinceNow: 1_800) }
        func started() -> DispatchTime { DispatchTime.now() }
        func ticks() -> UInt64 { mach_absolute_time() }
        func timer() -> ContinuousClock { ContinuousClock() }
        func waitForReply() async throws { try await Task.sleep(for: .seconds(1)) }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function     | source                      | kind            | line |
        | orderedAt    | Date()                      | wall clock      | 1    |
        | openedAt     | Date.now                    | wall clock      | 2    |
        | pickUpTime   | Date(timeIntervalSinceNow:) | offset from now | 3    |
        | started      | DispatchTime.now            | monotonic clock | 4    |
        | ticks        | mach_absolute_time()        | monotonic clock | 5    |
        | timer        | ContinuousClock()           | clock           | 6    |
        | waitForReply | Task.sleep                  | sleep           | 7    |

    Scenario: Chance, a new identifier, and the user's settings
      Given the Swift file:
        """swift
        func discount() -> Int { Int.random(in: 5...20) }
        func winner(_ customers: [String]) -> String? { customers.randomElement() }
        func playlist(_ songs: [String]) -> [String] { songs.shuffled() }
        func orderNumber() -> UUID { UUID() }
        func language() -> Locale { Locale.current }
        func timeZone() -> TimeZone { TimeZone.current }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function    | source            | kind        | line |
        | discount    | .random(…)        | random      | 1    |
        | winner      | .randomElement(…) | random      | 2    |
        | playlist    | .shuffled(…)      | random      | 3    |
        | orderNumber | UUID()            | identity    | 4    |
        | language    | Locale.current    | environment | 5    |
        | timeZone    | TimeZone.current  | environment | 6    |

  Rule: The line is the one the expression starts on

    Scenario: In a longer body, inside another call, and at the end of a chain
      A chain of calls is one expression. So the line is that of songs, not of .shuffled().

      Given the Swift file:
        """swift
        func order(_ items: [Item]) -> Order {
            let total = items.map(\.price).reduce(0, +)
            return Order(
                items: items,
                total: total,
                placed: Foundation.Date()
            )
        }
        func evening(_ songs: [Song]) -> [Song] {
            let quiet = songs
                .filter(\.isQuiet)
                .shuffled()
            return quiet
        }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function | source       | kind       | line |
        | order    | Date()       | wall clock | 6    |
        | evening  | .shuffled(…) | random     | 10   |

  Rule: What was given isn't a source

    Scenario: A generator, a clock, or the time itself, passed in by the caller
      A test can pass its own, and then knows what comes out.

      Given the Swift file:
        """swift
        func discount(_ dice: inout Dice) -> Int { Int.random(in: 5...20, using: &dice) }
        func playlist(_ songs: [String], _ dice: inout Dice) -> [String] { songs.shuffled(using: &dice) }
        func waitForReply(_ clock: TestClock) async throws { try await Task.sleep(for: .seconds(1), clock: clock) }
        func started(_ clock: TestClock) -> TestClock.Instant { clock.now }
        func pickUpTime(orderedAt: Date) -> Date { orderedAt.addingTimeInterval(1_800) }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function     | source |
        | discount     |        |
        | playlist     |        |
        | waitForReply |        |
        | started      |        |
        | pickUpTime   |        |

    Scenario: Of the functions refuted for a name, the ones that really get something new
      PurityInferrer refutes all six and gives both of a pair the same reason. Asking for the source as well lets a
      tool say which of them to change, or word its message with more care where there is none.

      Given the Swift file:
        """swift
        func now() -> Date { Date() }
        func restored(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
        func new() -> UUID { UUID() }
        func parsed(_ text: String) -> UUID? { UUID(uuidString: text) }
        func roll() -> Int { Int.random(in: 1...6) }
        func rollWith(_ dice: inout Dice) -> Int { Int.random(in: 1...6, using: &dice) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                        |
        | now      | refuted | references the nondeterminism marker `Date`   |
        | restored | refuted | references the nondeterminism marker `Date`   |
        | new      | refuted | references the nondeterminism marker `UUID`   |
        | parsed   | refuted | references the nondeterminism marker `UUID`   |
        | roll     | refuted | references the nondeterminism marker `random` |
        | rollWith | refuted | references the nondeterminism marker `random` |
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function | source     | kind       |
        | now      | Date()     | wall clock |
        | restored |            |            |
        | new      | UUID()     | identity   |
        | parsed   |            |            |
        | roll     | .random(…) | random     |
        | rollWith |            |            |

  Rule: A name isn't a source by itself, but a call to random() or shuffled() without using: is, on any value

    Scenario: Names of the project's own
      now and current count only after the name of a type that is known for them, such as Date or Locale. For a call to
      random() the value's type can't be seen, so it counts even if the project's own function picks nothing by chance.

      Given the Swift file:
        """swift
        func price(_ price: Double, random: Double) -> Double { price * random }
        func isMixed(_ playlist: Playlist) -> Bool { playlist.shuffled }
        func plan(_ account: Account) -> Plan { account.plans.current }
        func greeting(_ greetings: Greetings) -> String { greetings.random() }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function | source     | kind   |
        | price    |            |        |
        | isMixed  |            |        |
        | plan     |            |        |
        | greeting | .random(…) | random |

  Rule: Finding nothing doesn't mean that nothing is there

    Scenario: A call to another function, and the time without the name Date
      Calls aren't followed. The short ways to read the time are left out on purpose: the linter that reports these
      sources would otherwise report more than its rules say. PurityInferrer and ClockDeterminismRefuter know them.

      Given the Swift file:
        """swift
        func orderedAt() -> Date { Date() }
        func receipt() -> Receipt { Receipt(orderedAt()) }
        func isLate(_ due: Date) -> Bool { due < .now }
        func timeLeft(_ due: Date) -> Double { due.timeIntervalSinceNow }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function  | source |
        | orderedAt | Date() |
        | receipt   |        |
        | isLate    |        |
        | timeLeft  |        |
      When clock reads are looked for in every function
      Then the clock reads are:
        | function  | reads                |
        | orderedAt | Date()               |
        | receipt   |                      |
        | isLate    | .now                 |
        | timeLeft  | timeIntervalSinceNow |

    # PurityInferrer refutes all of these for a name. Should they be sources too, or is each left out for a reason that
    # the docs should give?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/119
    @undecided
    Scenario: Shuffling in place, a generator made in the function, the calendar and the process
      Given the Swift file:
        """swift
        func mix(_ songs: inout [String]) { songs.shuffle() }
        func roll() -> Int { var dice = SystemRandomNumberGenerator(); return Int.random(in: 1...6, using: &dice) }
        func firstWeekday() -> Int { Calendar.current.firstWeekday }
        func isTest() -> Bool { ProcessInfo.processInfo.arguments.contains("test") }
        """
      When sources of nondeterminism are looked for in every function
      Then the sources are:
        | function     | source |
        | mix          |        |
        | roll         |        |
        | firstWeekday |        |
        | isTest       |        |
