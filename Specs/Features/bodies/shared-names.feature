Feature: Functions of different types with the same name
  The library reads only the code's text, so it doesn't know which type a call is on. Functions with the same name and
  labels are one function to it, whatever type they belong to: handle(_:context:) in every handler of a server, for
  example. What is found out about one of them is taken to be true of all.

  combining.feature says how their effects are combined. This feature is about what that does to functions that have
  nothing but the name in common.

  Rule: Without declarations, one unsafe function makes all with its name and labels unsafe

    # HealthHandler can be called again without harm, and its own body shows nothing else. A project has many functions
    # with the same name and labels, so one of them can mark dozens of harmless ones. Should a function be judged by
    # its own body, and share an answer only for calls that could be to any of them?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/141
    @undecided
    Scenario: A handler that only answers "OK" is as unsafe as the one that sends mail
      Given the Swift file:
        """swift
        struct WelcomeHandler {
            func handle(_ request: Request, context: Context) { mailer.send(letter) }
        }
        """
      And another Swift file:
        """swift
        struct HealthHandler {
            func handle(_ request: Request, context: Context) -> String { "OK" }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        | depth | rests on |
        | handle   | nonIdempotent | 1     | a guess  |
        | handle   | nonIdempotent | 1     | a guess  |

    # Neither total nor receipt has anything to do with mail. Should a guess about another type reach them?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/141
    @undecided
    Scenario: So is everything that calls any of them
      Given the Swift file:
        """swift
        struct Outbox {
            func add(_ letter: Letter) { mailer.send(letter) }
        }
        struct Price {
            func add(_ cents: Int) -> Int { amount + cents }
        }
        """
      And another Swift file:
        """swift
        func total(of price: Price) -> Int { price.add(50) }
        func receipt(for price: Price) -> String { "Total: \(total(of: price))" }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on |
        | add      | nonIdempotent | 1     | a guess  |
        | add      | nonIdempotent | 1     | a guess  |
        | total    | nonIdempotent | 2     | a guess  |
        | receipt  | nonIdempotent | 3     | a guess  |

    Scenario: Another label in the call is enough to keep them apart
      The same two types, but a letter is added with add(letter:). A label that the call leaves out, because the
      parameter has a default value, doesn't help.

      Given the Swift file:
        """swift
        struct Outbox {
            func add(letter: Letter) { mailer.send(letter) }
        }
        struct Price {
            func add(_ cents: Int) -> Int { amount + cents }
        }
        """
      And another Swift file:
        """swift
        func total(of price: Price) -> Int { price.add(50) }
        func remind(_ outbox: Outbox) { outbox.add(letter: reminder) }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on |
        | add      | nonIdempotent | 1     | a guess  |
        | add      | none          |       |          |
        | total    | none          |       |          |
        | remind   | nonIdempotent | 2     | a guess  |

  Rule: What one author declares goes for all with its name and labels that declare nothing

    # Its author said nothing, its body sends mail, and the call names its type. Still a tool is told that an author
    # declared it safe to run twice. Should a body that shows something less safe count for more here?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/132
    @undecided
    Scenario: A handler that sends mail counts as declared idempotent because another one is
      The same call in deliver, whose name no one else uses, is recognised as unsafe.

      Given the Swift file:
        """swift
        struct StockHandler {
            /// @lint.effect idempotent
            func handle(_ order: Order, context: Context) { stock[order.id] = order.count }
        }
        """
      And another Swift file:
        """swift
        struct MailHandler {
            func handle(_ order: Order, context: Context) { mailer.send(order) }
        }
        func confirm() { MailHandler().handle(order, context: context) }
        func deliver() { mailer.send(order) }
        """
      When the effect of every function is inferred from its body
      Then the symbol table has:
        | signature          | effect        | source            |
        | confirm()          | idempotent    | its body, depth 1 |
        | deliver()          | nonIdempotent | its body, depth 1 |
        | handle(_:context:) | idempotent    | declared          |

    # The call prints, and a tool that trusts the answer may run it thousands of times. In combining.feature every
    # function with the same name has to be pure, but here the one that prints isn't looked at. Should it be?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/132
    @undecided
    Scenario: A function that calls one that prints is pure, because another author declared theirs pure
      Given the Swift file:
        """swift
        struct Price {
            /// @lint.effect pure
            func rounded() -> Int { (cents + 50) / 100 }
        }
        struct Weight {
            func rounded() -> Int { print("rounding"); return grams / 1000 }
        }
        func shelf(for weight: Weight) -> Int { weight.rounded() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect | depth | rests on     |
        | rounded  | none   |       |              |
        | rounded  | none   |       |              |
        | shelf    | pure   | 1     | declarations |
