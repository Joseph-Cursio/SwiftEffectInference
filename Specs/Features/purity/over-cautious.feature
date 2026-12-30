Feature: Pure functions that are refuted all the same
  PurityInferrer reads names, not types, and one function at a time. Where a name it knows could
  mean something harmless, it says refuted, because a wrong "pure" can get a function with side effects run thousands of
  times by a test. So some functions are refuted that do nothing wrong. A name or a call that it doesn't know isn't held
  against a function: see library-effects.feature.

  For a tool this is the safe mistake, but not a free one. A tool that suggests what to test says nothing about these
  functions, and one that shows the reason sends an author to look at harmless code. This feature shows the usual cases,
  each beside a way to write it that isn't refuted.

  Rule: Most names on the lists count, whatever they name in this project

    markers.feature has the lists, and the few names that count only in the library's own form, such as sleep and time.

    Scenario: A parameter, a case or a type refutes if it shares a name with something impure
      A parameter counts where the body uses it. With a second name for use in the body, the function is pure, but a
      caller has to write the first name, and is refuted for it. Only another first name helps both.

      Given the Swift file:
        """swift
        func discount(_ price: Double, random: Double) -> Double { price * random }
        func discountBy(_ price: Double, random share: Double) -> Double { price * share }
        func halfPrice(_ price: Double) -> Double { discountBy(price, random: 0.5) }
        func isMixed(_ playlist: Playlist) -> Bool { playlist.order == .shuffled }
        func isInOrder(_ playlist: Playlist) -> Bool { playlist.order == .byTitle }
        func nextStep(_ order: Order) -> Bakery.Process { Bakery.Process(step: order.step + 1) }
        func nextStage(_ order: Order) -> Bakery.Stage { Bakery.Stage(step: order.step + 1) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function   | verdict | reason                                          |
        | discount   | refuted | references the nondeterminism marker `random`   |
        | discountBy | pure    |                                                 |
        | halfPrice  | refuted | references the nondeterminism marker `random`   |
        | isMixed    | refuted | references the nondeterminism marker `shuffled` |
        | isInOrder  | pure    |                                                 |
        | nextStep   | refuted | references the side-effect marker `Process`     |
        | nextStage  | pure    |                                                 |

    # The README says that Date(timeIntervalSince1970:) refutes on purpose, as only the name is read. But the same date
    # written as .init(…) is pure, so the verdict depends on the spelling. A tool leaves out functions that convert or
    # parse dates and identifiers, which are good ones to test. Should a Date or UUID made from what the function was
    # given refute? This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/126
    @undecided
    Scenario: A date made from a number, or an identifier read from text, depends on how it is written
      Given the Swift file:
        """swift
        func paidAt(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
        func paidAtShort(_ seconds: Double) -> Date { .init(timeIntervalSince1970: seconds) }
        func orderID(_ text: String) -> UUID? { UUID(uuidString: text) }
        func orderIDShort(_ text: String) -> UUID? { .init(uuidString: text) }
        func noDeadline() -> Date { Date.distantFuture }
        func noDeadlineShort() -> Date { .distantFuture }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function        | verdict | reason                                      |
        | paidAt          | refuted | references the nondeterminism marker `Date` |
        | paidAtShort     | pure    |                                             |
        | orderID         | refuted | references the nondeterminism marker `UUID` |
        | orderIDShort    | pure    |                                             |
        | noDeadline      | refuted | references the nondeterminism marker `Date` |
        | noDeadlineShort | pure    |                                             |

  Rule: A force unwrap, an assert or a precondition refutes, even where it can never stop the program

    Scenario: A force unwrap refutes even right after a check
      Nothing works out which values can reach the exclamation mark. Without one, there is nothing to work out.

      Given the Swift file:
        """swift
        func shipping(_ weight: Double?) -> Double { weight != nil ? weight! * 2 : 0 }
        func shippingIfKnown(_ weight: Double?) -> Double { if let weight { weight * 2 } else { 0 } }
        func shop() -> URL { URL(string: "https://example.com")! }
        func shopIfValid() -> URL? { URL(string: "https://example.com") }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function        | verdict | reason                         |
        | shipping        | refuted | can trap: a force unwrap (`!`) |
        | shippingIfKnown | pure    |                                |
        | shop            | refuted | can trap: a force unwrap (`!`) |
        | shopIfValid     | pure    |                                |

    # A function that throws for a wrong input is pure but partial, and one that stops for it with precondition is
    # refuted. An assert can be there only to state what is always true, and isn't even run in a release build. So a
    # tool leaves out the functions whose authors check their work. Should these refute outright, or be pure but
    # partial as well? This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/140
    @undecided
    Scenario: A check with assert or precondition refutes, and the same check with throw doesn't
      Given the Swift file:
        """swift
        func stars(_ rating: Int) -> Int {
            let stars = min(max(rating, 0), 5)
            assert(stars <= 5)
            return stars
        }
        func each(_ total: Int, for people: Int) -> Int {
            precondition(people > 0)
            return total / people
        }
        func eachOrThrow(_ total: Int, for people: Int) throws -> Int {
            guard people > 0 else { throw BillError.nobody }
            return total / people
        }
        func eachOrNil(_ total: Int, for people: Int) -> Int? {
            guard people > 0 else { return nil }
            return total / people
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict          | reason                   |
        | stars       | refuted          | can trap: `assert`       |
        | each        | refuted          | can trap: `precondition` |
        | eachOrThrow | pure but partial |                          |
        | eachOrNil   | pure             |                          |

  Rule: A function that passes on another's error is refuted, though the other is in the same file

    # total does nothing that quantity doesn't, and quantity is pure but partial. Only the try is seen, not what is
    # tried, so a tool leaves out every parser that is built from smaller ones. Should a try refute when the function it
    # calls can be read and is pure but partial? This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/140
    @undecided
    Scenario: A parser that uses another parser is refuted, and the other isn't
      Handling the error, instead of passing it on, leaves a function that doesn't throw, and there a try doesn't count.

      Given the Swift file:
        """swift
        func quantity(_ text: String) throws -> Int {
            guard let number = Int(text) else { throw OrderError.notANumber }
            return number
        }
        func total(_ lines: [String]) throws -> Int { try lines.map(quantity).reduce(0, +) }
        func double(_ text: String) throws -> Int { try quantity(text) * 2 }
        func totalOrZero(_ lines: [String]) -> Int { (try? lines.map(quantity).reduce(0, +)) ?? 0 }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict          | reason                                      |
        | quantity    | pure but partial |                                             |
        | total       | refuted          | propagates an error out of a callee (`try`) |
        | double      | refuted          | propagates an error out of a callee (`try`) |
        | totalOrZero | pure             |                                             |
