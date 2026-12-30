Feature: Running out of time while following effects
  Following effects from function to function stops after 30 seconds, or after the time the tool allows. What was found
  by then stands. Nothing tells the tool that it stopped early, so it can't tell its user either.

  How far it gets in, say, one second differs from one machine to the next. So these scenarios allow no time at all, or
  limit how often the files are gone through, which cuts the work short at the same place everywhere.

  Rule: An effect that wasn't reached in time looks like one that isn't there

    # A tool on a busy machine reports fewer unsafe functions than the day before, and nobody can see why.
    # Should the caller be told that it stopped too soon?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/66
    @undecided
    Scenario: With no time left, unsafe functions look like one that does nothing
      First with the usual time, then with none.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func checkOut() { pay() }
        func pay() { charge() }
        func confirm() { mailer.send(letter) }
        func wait() {}
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | charge   | none          |       |              |
        | checkOut | nonIdempotent | 2     | declarations |
        | pay      | nonIdempotent | 1     | declarations |
        | confirm  | nonIdempotent | 1     | a guess      |
        | wait     | none          |       |              |
      When effects are followed from function to function, with no time left
      Then the bodies give:
        | function | effect | depth | rests on |
        | charge   | none   |       |          |
        | checkOut | none   |       |          |
        | pay      | none   |       |          |
        | confirm  | none   |       |          |
        | wait     | none   |       |          |

  Rule: An effect that was found can be safer than the real one

    # A missing answer can make a tool careful. This one can't, as it looks like any other. Should the caller be told
    # that it isn't final?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/66
    @undecided
    Scenario: A function that notes something and then charges the card seems only to note something
      The call of note is known at once, and the charge is three functions further on. Here the work is cut short by
      the number of times, as time would do it.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect observational
        func note() {}

        func order() { note(); checkOut() }
        func checkOut() { pay() }
        func pay() { charge() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on     |
        | charge   | none          |              |
        | note     | none          |              |
        | order    | nonIdempotent | declarations |
        | checkOut | nonIdempotent | declarations |
        | pay      | nonIdempotent | declarations |
      When effects are followed from function to function, at most 1 times
      Then the bodies give:
        | function | effect        | rests on     |
        | charge   | none          |              |
        | note     | none          |              |
        | order    | observational | declarations |
        | checkOut | nonIdempotent | declarations |
        | pay      | nonIdempotent | declarations |

  Rule: What authors declared doesn't depend on the time

    Scenario: Declared effects are there, and calls find them, with no time left
      Collecting them is a step of its own, which has no time limit.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect idempotent
        func save(_ note: String) {}
        """
      And another Swift file:
        """swift
        func pay() {
            charge()
            save("paid")
        }
        """
      When effects are followed from function to function, with no time left
      Then the symbol table has:
        | signature | effect        | source   |
        | charge()  | nonIdempotent | declared |
        | save(_:)  | idempotent    | declared |
      And the calls find:
        | call         | effect        | declaration |
        | charge()     | nonIdempotent | charge()    |
        | save("paid") | idempotent    | save(_:)    |
