Feature: Following effects without guessing
  If nobody declared the effect of a function, a call to it can be guessed from its name: send sounds unsafe to run
  twice. Guesses are often right, but a tool that blocks a change or withholds a test may not want to act on them. It is
  the tool that passes the guesses in, so it can leave them out, and get only answers that rest on declarations.

  Rule: Every answer rests on what an author declared

    Scenario: A declared effect is followed as far as ever, and a name counts for nothing
      Not even the name of a framework's function, such as Fluent's save, or of a logger's.

      Given the Swift file:
        """swift
        import Fluent

        /// @lint.effect non_idempotent
        func charge() {}

        func pay() { charge() }
        func confirm() { mailer.send(letter) }
        func keep() { order.save(on: database) }
        func log() { logger.info("Paid") }
        """
      And another Swift file:
        """swift
        func checkOut() { pay(); confirm() }
        func close() { confirm() }
        """
      When effects are followed from function to function, without guessing
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | charge   | none          |       |              |
        | pay      | nonIdempotent | 1     | declarations |
        | confirm  | none          |       |              |
        | keep     | none          |       |              |
        | log      | none          |       |              |
        | checkOut | nonIdempotent | 2     | declarations |
        | close    | none          |       |              |

    Scenario: A function that only sounds unsafe, or only sounds safe, has the effect its body shows
      So does a function that calls it.

      Given the Swift file:
        """swift
        /// @lint.effect observational
        func note() {}
        /// @lint.effect non_idempotent
        func charge() {}

        func insert(line: String) { note() }
        func addLine() { insert(line: "Tea") }
        func upsert(payment: Int) { charge() }
        func settle() { upsert(payment: 5) }
        """
      When effects are followed from function to function, without guessing
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | note     | none          |       |              |
        | charge   | none          |       |              |
        | insert   | observational | 1     | declarations |
        | addLine  | observational | 2     | declarations |
        | upsert   | nonIdempotent | 1     | declarations |
        | settle   | nonIdempotent | 2     | declarations |

    Scenario: A guess about one function no longer marks others with its name
      With guesses, all three would be unsafe, as in shared-names.feature.

      Given the Swift file:
        """swift
        struct Outbox {
            func add(_ letter: Letter) { mailer.send(letter) }
        }
        struct Price {
            func add(_ cents: Int) -> Int { amount + cents }
        }
        func total(of price: Price) -> Int { price.add(50) }
        """
      When effects are followed from function to function, without guessing
      Then the bodies give:
        | function | effect |
        | add      | none   |
        | add      | none   |
        | total    | none   |

  Rule: A call that would have been guessed is left out of the answer

    # A tool that leaves guesses out to be careful is told that remind only takes a note. Passing over the answers that
    # rest on a guess would have given it no answer instead. Should an answer say that it left out a call?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/91
    @undecided
    Scenario: A function that also sends mail looks safer than with guesses
      First with guesses, then without.

      Given the Swift file:
        """swift
        /// @lint.effect observational
        func note() {}

        func remind() { note(); mailer.send(letter) }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on |
        | note     | none          |          |
        | remind   | nonIdempotent | a guess  |
      When effects are followed from function to function, without guessing
      Then the bodies give:
        | function | effect        | rests on     |
        | note     | none          |              |
        | remind   | observational | declarations |
