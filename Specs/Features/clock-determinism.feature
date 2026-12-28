Feature: Clocks a function reads on its own
  An author can claim that a function is clock-deterministic: that its result doesn't change with the time, given the
  clock it is passed. ClockDeterminismRefuter looks for proof of the opposite, a place in the body that gets the time
  without being given it. It never confirms the claim: finding nothing only means that it has no opinion, because the
  function may still call another one that reads a clock.

  Rule: Getting the time without being given it is a clock read

    Scenario: The time now, a clock of its own, or a sleep on the system's clock
      Given the Swift file:
        """swift
        func stamp() -> Date { Date() }
        func current() -> Date { Date.now }
        func soon() -> Date { Date(timeIntervalSinceNow: 60) }
        func seconds() -> Double { CFAbsoluteTimeGetCurrent() }
        func uptime() -> DispatchTime { DispatchTime.now() }
        func ticks() -> UInt64 { mach_absolute_time() }
        func measured() -> Duration { ContinuousClock().measure { work() } }
        func pause() async throws { try await Task.sleep(for: .seconds(1)) }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads                       |
        | stamp    | Date()                      |
        | current  | Date.now                    |
        | soon     | Date(timeIntervalSinceNow:) |
        | seconds  | CFAbsoluteTimeGetCurrent()  |
        | uptime   | DispatchTime.now            |
        | ticks    | mach_absolute_time()        |
        | measured | ContinuousClock()           |
        | pause    | Task.sleep                  |

    Scenario Outline: A sleep on <clock>
      It is the system's clock, though it is passed as an argument.

      Given the Swift file:
        """swift
        func pause() async throws { try await Task.sleep(for: .seconds(1), clock: <clock>) }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads      |
        | pause    | Task.sleep |

      Examples:
        | clock                      |
        | .continuous                |
        | .suspending                |
        | ContinuousClock.continuous |

    Scenario: A clock or a date that was passed in isn't one
      Neither is a date with a fixed start, nor Date as a type.

      Given the Swift file:
        """swift
        func wait(on clock: ContinuousClock) async throws {
            try await clock.sleep(until: clock.now.advanced(by: .seconds(1)))
        }
        func pause(on clock: some Clock<Duration>) async throws {
            try await Task.sleep(for: .seconds(1), clock: clock)
        }
        func later(than date: Date) -> Date { date.addingTimeInterval(60) }
        func decoded(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads |
        | wait     |       |
        | pause    |       |
        | later    |       |
        | decoded  |       |

    Scenario Outline: Other ways to read the time now: <read>
      Given the Swift file:
        """swift
        <function>
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads  |
        | f        | <read> |

      Examples:
        | read                                | function                                                                           |
        | .now                                | func f(_ date: Date) -> Bool { date < .now }                                       |
        | .now                                | func f(_ queue: Queue) { queue.asyncAfter(deadline: .now() + 1) {} }               |
        | timeIntervalSinceNow                | func f(_ date: Date) -> Double { date.timeIntervalSinceNow }                       |
        | isDateInToday                       | func f(_ date: Date, _ days: Calendar) -> Bool { days.isDateInToday(date) }        |
        | Date.timeIntervalSinceReferenceDate | func f() -> Double { Date.timeIntervalSinceReferenceDate }                         |
        | DateInterval()                      | func f() -> DateInterval { DateInterval() }                                        |
        | secondsFromGMT                      | func f(_ zone: TimeZone) -> Int { zone.secondsFromGMT() }                          |
        | formatted(.relative)                | func f(_ date: Date) -> String { date.formatted(.relative(presentation: .named)) } |

    Scenario: The same names where they read nothing
      A pattern can name an enum's case called now, a parameter can have any name, a date's own
      timeIntervalSinceReferenceDate is that date, and some calls are given their instant.

      Given the Swift file:
        """swift
        func isDue(_ strategy: Strategy) -> Bool { switch strategy { case .now: true; default: false } }
        func isPast(timeIntervalSinceNow: Double) -> Bool { timeIntervalSinceNow < 0 }
        func age(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
        func offset(_ zone: TimeZone, on date: Date) -> Int { zone.secondsFromGMT(for: date) }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads |
        | isDue    |       |
        | isPast   |       |
        | age      |       |
        | offset   |       |

    Scenario: Making a clock is what counts, not using it
      A clock that is made here and one that is passed in are used in the same way, so the use can't tell them apart.

      Given the Swift file:
        """swift
        func elapsed() -> Duration {
            let clock = ContinuousClock()
            let start = clock.now
            work()
            return start.duration(to: clock.now)
        }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads             | line |
        | elapsed  | ContinuousClock() | 2    |

    Scenario: Only the first is given
      Given the Swift file:
        """swift
        func log(_ clock: TestClock) {
            print(clock.now)
            print(SuspendingClock())
            print(Date())
        }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads             | line |
        | log      | SuspendingClock() | 3    |

    Scenario: Randomness has nothing to do with the time
      It makes a function impure, but doesn't contradict the claim.

      Given the Swift file:
        """swift
        func identifier() -> UUID { UUID() }
        func deal(_ cards: [Int]) -> [Int] { cards.shuffled() }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function   | reads |
        | identifier |       |
        | deal       |       |
      When the purity of every function is inferred
      Then the verdicts are:
        | function   | verdict |
        | identifier | refuted |
        | deal       | refuted |

  Rule: Everything written in the body counts, and nothing outside it

    Scenario: A read in a closure or a nested function
      Even if it runs later, or never.

      Given the Swift file:
        """swift
        func start() { Task { record(Date()) } }
        func outer() {
            func inner() -> Date { Date() }
        }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads  | line |
        | start    | Date() | 1    |
        | outer    | Date() | 3    |
        | inner    | Date() | 3    |

    Scenario: A call isn't followed, and a requirement has no body
      Given the Swift file:
        """swift
        func stamp() -> Date { Date() }
        func label() -> String { stamp().description }
        protocol Timer { func time() -> Date }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads  |
        | stamp    | Date() |
        | label    |        |
        | time     |        |

  Rule: A read contradicts the claim only where an author made it

    Scenario: With the attribute, with the doc comment, and without a claim
      Given the Swift file:
        """swift
        @ClockDeterministic func debounce() async throws { try await Task.sleep(for: .seconds(1)) }
        /// @lint.determinism clock_deterministic
        func throttle() -> Date { Date() }
        func stamp() -> Date { Date() }
        @ClockDeterministic func wait(on clock: TestClock) async { await clock.advance() }
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads      | contradicts its claim |
        | debounce | Task.sleep | yes                   |
        | throttle | Date()     | yes                   |
        | stamp    | Date()     | no                    |
        | wait     |            | no                    |

    # A test can pass its own time, but a caller that passes none gets the system's. Should this contradict the claim?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/108
    @undecided
    Scenario: A default value that reads the clock doesn't
      Given the Swift file:
        """swift
        @ClockDeterministic func stamp(now: Date = Date()) -> Date { now }
        @ClockDeterministic func wait(clock: ContinuousClock = ContinuousClock()) async throws {}
        """
      When clock reads are looked for in every function
      Then the clock reads are:
        | function | reads | contradicts its claim |
        | stamp    |       | no                    |
        | wait     |       | no                    |

  Rule: A variable or a closure can be asked about as well

    Scenario: A variable, by its value or its getter
      Given the Swift file:
        """swift
        let handler = { record(Date()) }
        var today: Date { Date.now }
        let start = Date(), end = Date.now
        let epoch = Date(timeIntervalSince1970: 0)
        """
      When clock reads are looked for in every variable
      Then the clock reads are:
        | variable | reads    |
        | handler  | Date()   |
        | today    | Date.now |
        | start    | Date()   |
        | epoch    |          |

    Scenario: A closure
      Given the Swift file:
        """swift
        let stamped = items.map { ($0, Date()) }
        let sorted = items.sorted { $0.date < $1.date }
        """
      When clock reads are looked for in every closure
      Then the clock reads are:
        | closure | reads  |
        | stamped | Date() |
        | sorted  |        |
