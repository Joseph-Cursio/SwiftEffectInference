Feature: Following effects from function to function
  The other features in bodies/ look one call deep: at what a function calls, not at what those functions call. A
  project can also ask to follow the calls further, through functions without a declared effect, in any of its files.

  That goes through the files again and again, until no effect changes. It stops after five more times, or after 30
  seconds, unless the project asks for something else.

  Rule: Following is a choice

    Scenario: Without it, an effect goes one call far
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func pay() { charge() }
        """
      And another Swift file:
        """swift
        func checkOut() { pay() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | charge   | none          |       |              |
        | pay      | nonIdempotent | 1     | declarations |
        | checkOut | none          |       |              |

    Scenario: With it, the depth says how far the effect came
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func shop() { checkOut() }
        func checkOut() { pay() }
        func pay() { charge() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | charge   | none          |       |              |
        | shop     | nonIdempotent | 3     | declarations |
        | checkOut | nonIdempotent | 2     | declarations |
        | pay      | nonIdempotent | 1     | declarations |

    Scenario: Through any of the files, and through closures with a name
      Each file's own imports count for the calls in it, so saving is known only in the file that imports Fluent.

      Given the Swift file:
        """swift
        import Fluent

        func keep() { user.save(on: db) }
        """
      And another Swift file:
        """swift
        let close: () -> Void = { keep() }
        func finish() { close() }
        func save() { user.save(on: db) }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on |
        | keep     | nonIdempotent | 1     | a guess  |
        | close    | nonIdempotent | 2     | a guess  |
        | finish   | nonIdempotent | 3     | a guess  |
        | save     | none          |       |          |

  Rule: The depth and what it rests on come from the calls that decide

    Scenario: The longest way to the most unsafe effect
      A safer call further away doesn't count, and one declaration is enough for the effect to rest on declarations.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect observational
        func note() {}

        func pay() { charge() }
        func mail() { mailer.send(letter) }
        func watch() { note() }
        func watchAll() { watch() }

        func longest() { charge(); pay() }
        func safer() { charge(); watchAll() }
        func either() { pay(); mail() }
        func guessed() { mail(); watchAll() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | charge   | none          |       |              |
        | note     | none          |       |              |
        | pay      | nonIdempotent | 1     | declarations |
        | mail     | nonIdempotent | 1     | a guess      |
        | watch    | observational | 1     | declarations |
        | watchAll | observational | 2     | declarations |
        | longest  | nonIdempotent | 2     | declarations |
        | safer    | nonIdempotent | 1     | declarations |
        | either   | nonIdempotent | 2     | declarations |
        | guessed  | nonIdempotent | 2     | a guess      |

    Scenario: An effect that is found later, and is more unsafe, takes over
      The first time through, only the calls of info and note are known. What the effect rests on changes with it.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect observational
        func note() {}

        func finish() { logger.info("x"); pay() }
        func pay() { charge() }
        func close() { note(); mail() }
        func mail() { mailer.send(letter) }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth | rests on     |
        | charge   | none          |       |              |
        | note     | none          |       |              |
        | finish   | nonIdempotent | 2     | declarations |
        | pay      | nonIdempotent | 1     | declarations |
        | close    | nonIdempotent | 2     | a guess      |
        | mail     | nonIdempotent | 1     | a guess      |

  Rule: What a body shows counts for more than a name

    Scenario: A function that only sounds unsafe
      Without any call whose effect is known, there is only the name to go by, as for sendNothing.

      Given the Swift file:
        """swift
        /// @lint.effect observational
        func note() {}

        func insert(line: String) { note() }
        func sendNothing() {}
        func close() { sendNothing() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function    | effect        | rests on     |
        | note        | none          |              |
        | insert      | observational | declarations |
        | sendNothing | none          |              |
        | close       | nonIdempotent | a guess      |

    Scenario: A function that only sounds safe, and a call to it
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func upsert(line: String) { charge() }
        func keepLine() { upsert(line: "x") }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on     |
        | charge   | none          |              |
        | upsert   | nonIdempotent | declarations |
        | keepLine | nonIdempotent | declarations |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/87
    @wip
    Scenario: A call to a function that only sounds unsafe
      Given the Swift file:
        """swift
        /// @lint.effect observational
        func note() {}

        func insert(line: String) { note() }
        func addLine() { insert(line: "x") }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on     |
        | note     | none          |              |
        | insert   | observational | declarations |
        | addLine  | observational | declarations |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/44
    @wip
    Scenario: A call that leaves something out finds its function
      A call can leave out an argument with a default value, and the label of a closure at its end.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect non_idempotent
        func perform(action: () -> Void) {}

        func pay(amount: Int, later: Bool = false) { charge() }
        func run(action: () -> Void) { charge() }

        func payNow() { pay(amount: 1) }
        func runIt() { run { } }
        func performIt() { perform { } }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function  | effect        |
        | charge    | none          |
        | perform   | none          |
        | pay       | nonIdempotent |
        | run       | nonIdempotent |
        | payNow    | nonIdempotent |
        | runIt     | nonIdempotent |
        | performIt | nonIdempotent |

  Rule: Functions that call each other don't keep it going for ever

    Scenario: A function that calls itself, and two that call each other
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func retry() { charge(); retry() }
        func ping() { charge(); pong() }
        func pong() { ping() }
        func idle() { idle() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | retry    | nonIdempotent |
        | ping     | nonIdempotent |
        | pong     | nonIdempotent |
        | idle     | none          |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/92
    @wip
    Scenario: The way to a declaration doesn't get longer by going in a circle
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func retry() { charge(); retry() }
        func first() { second() }
        func second() { third() }
        func third() { charge() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | depth |
        | charge   | none          |       |
        | retry    | nonIdempotent | 1     |
        | first    | nonIdempotent | 3     |
        | second   | nonIdempotent | 2     |
        | third    | nonIdempotent | 1     |

  Rule: It stops after a number of times

    Scenario: Five more times, if the project doesn't say
      The first time finds the effect of one, and each time after that one function more.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func seven() { six() }
        func six() { five() }
        func five() { four() }
        func four() { three() }
        func three() { two() }
        func two() { one() }
        func one() { charge() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | seven    | none          |
        | six      | nonIdempotent |
        | five     | nonIdempotent |
        | four     | nonIdempotent |
        | three    | nonIdempotent |
        | two      | nonIdempotent |
        | one      | nonIdempotent |

    # Should the caller be told that it stopped too soon?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/66
    @undecided
    Scenario: Functions further away are left out, and the depth goes no higher than the limit
      Nothing says that more was to be found. Here checkOut is two calls away from charge.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func shop() { checkOut() }
        func checkOut() { pay() }
        func pay() { charge() }
        """
      When effects are followed from function to function, at most 1 times
      Then the bodies give:
        | function | effect        | depth |
        | charge   | none          |       |
        | shop     | none          |       |
        | checkOut | nonIdempotent | 1     |
        | pay      | nonIdempotent | 1     |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/66
    @undecided
    Scenario: How far it gets depends on the order of the files
      What was found in one file is used in the files after it right away. Here pay comes first, and the scenario above
      has the same functions in one file. Only pure waits until all files have been looked at.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        func pay() { charge() }
        """
      And another Swift file:
        """swift
        func checkOut() { pay() }
        """
      And another Swift file:
        """swift
        func shop() { checkOut() }
        """
      When effects are followed from function to function, at most 1 times
      Then the bodies give:
        | function | effect        | depth |
        | charge   | none          |       |
        | pay      | nonIdempotent | 1     |
        | checkOut | nonIdempotent | 1     |
        | shop     | nonIdempotent | 1     |
