Feature: Reasons that a tool can show
  A tool passes the library's answers on to someone who has to decide what to change. "This function isn't pure" doesn't
  help them much, so an answer comes with a reason that is short enough to be part of a message.

  This feature shows what a reader can do with a reason. The features in purity/ and call-sites/ have all the reasons
  there are.

  Rule: The reason names what to change

    It doesn't say where that is: for a try or a force unwrap, an author has to look for it.
    https://github.com/Joseph-Cursio/SwiftEffectInference/issues/129

    Scenario: If nothing else is wrong, changing what it names makes the function pure
      Each function is followed by the one its author might write after reading the reason.

      Given the Swift file:
        """swift
        func total(_ prices: [Int]) -> Int { print(prices); return prices.reduce(0, +) }
        func totalOnly(_ prices: [Int]) -> Int { prices.reduce(0, +) }
        func cheapest(_ prices: [Int]) -> Int { prices.min()! }
        func cheapestIfAny(_ prices: [Int]) -> Int? { prices.min() }
        func isLate(_ due: Date, now: Date = Date()) -> Bool { due < now }
        func isLateAt(_ due: Date, now: Date) -> Bool { due < now }
        func words(_ letter: URL) -> Int { ((try? String(contentsOf: letter)) ?? "").split(separator: " ").count }
        func wordsIn(_ letter: String) -> Int { letter.split(separator: " ").count }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function      | verdict | reason                                                                 |
        | total         | refuted | references the side-effect marker `print`                              |
        | totalOnly     | pure    |                                                                        |
        | cheapest      | refuted | can trap: a force unwrap (`!`)                                         |
        | cheapestIfAny | pure    |                                                                        |
        | isLate        | refuted | the default value of `now` references the nondeterminism marker `Date` |
        | isLateAt      | pure    |                                                                        |
        | words         | refuted | reads a file: `String(contentsOf:)`                                    |
        | wordsIn       | pure    |                                                                        |

    Scenario: A function, a closure and a property get the same reason for the same name
      Given the Swift file:
        """swift
        func newOrder() -> Order { Order(number: UUID()) }
        let orders = baskets.map { basket in Order(number: UUID(), basket: basket) }
        var blankOrder: Order { Order(number: UUID()) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | reason                                      |
        | newOrder | references the nondeterminism marker `UUID` |
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | reason                                      |
        | orders  | references the nondeterminism marker `UUID` |
      When the purity of every property with accessors is inferred
      Then the verdicts are:
        | property   | reason                                      |
        | blankOrder | references the nondeterminism marker `UUID` |

    # The documentation of PurityRefutation.description gives this reason as its example, and says that a reason names
    # the thing rather than "nondeterminism". Today it is "references the nondeterminism marker `Date`", words that
    # only the library uses, and the same ones for a date that doesn't read the clock at all. Someone who gets that in
    # a message has to find out what it means before they can act on it.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/135
    @wip
    Scenario: The reason says in plain words what the code does
      Given the Swift file:
        """swift
        func orderedAt() -> Date { Date() }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict | reason                    |
        | orderedAt | refuted | reads the clock: `Date()` |

  Rule: There is one reason at a time

    Scenario: Taking away the first shows the next
      So an author may have to come back more than once, and a tool can't say how much is left to do.

      Given the Swift file:
        """swift
        func prize(_ gifts: [Gift]) -> Gift { print(gifts); return gifts.randomElement()! }
        func prizeAfterOneChange(_ gifts: [Gift]) -> Gift { gifts.randomElement()! }
        func prizeAfterTwo(_ gifts: [Gift], _ number: Int) -> Gift { gifts.dropFirst(number).first! }
        func prizeAfterThree(_ gifts: [Gift], _ number: Int) -> Gift? { gifts.dropFirst(number).first }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function            | verdict | reason                                               |
        | prize               | refuted | references the side-effect marker `print`            |
        | prizeAfterOneChange | refuted | references the nondeterminism marker `randomElement` |
        | prizeAfterTwo       | refuted | can trap: a force unwrap (`!`)                       |
        | prizeAfterThree     | pure    |                                                      |

  Rule: A guess says what it rests on

    Scenario: The name, how the name starts, what it is called on, or a framework
      "Not safe to run twice" is a guess when it comes from a name. An author who sees the name in the message can tell
      whether the guess is right. Where the library has no guess, it has no reason either.

      Given the Swift file:
        """swift
        import FluentKit

        send(letter)
        sendInvoice(order)
        logger.info("sent")
        order.save(on: database)
        weigh(letter)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call        | effect        | reason                                                |
        | send        | nonIdempotent | from the callee name `send`                           |
        | sendInvoice | nonIdempotent | from the callee-name prefix `send` (in `sendInvoice`) |
        | logger.info | observational | from logger-shaped receiver `logger.info`             |
        | order.save  | nonIdempotent | from the FluentKit ORM verb `save`                    |
        | weigh       | none          |                                                       |
