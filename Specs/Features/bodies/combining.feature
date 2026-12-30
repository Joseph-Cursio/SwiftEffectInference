Feature: What a function's calls add up to
  A function is as unsafe to repeat as the most unsafe call it makes. lattice.feature has the order of the effects, and
  calls.feature says which calls count.

  An inferred effect comes with two things that say how far to trust it: how many functions lie between it and a call
  whose effect was known, and whether that call's effect was declared or only guessed.

  Rule: The most unsafe call decides

    Scenario: One call, or several
      Given the Swift file:
        """swift
        /// @lint.effect pure
        func double(_ number: Int) -> Int { number * 2 }
        /// @lint.effect observational
        func note() {}
        /// @lint.effect idempotent
        func settle() {}
        /// @lint.effect externally_idempotent(by: key)
        func pay(key: String) {}
        /// @lint.effect non_idempotent
        func charge() {}

        func calculate() { double(2) }
        func watch() { double(2); note() }
        func tidy() { settle(); note() }
        func order() { settle(); pay(key: "a") }
        func buy() { charge(); pay(key: "a"); note() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function  | effect                        |
        | double    | none                          |
        | note      | none                          |
        | settle    | none                          |
        | pay       | none                          |
        | charge    | none                          |
        | calculate | pure                          |
        | watch     | observational                 |
        | tidy      | idempotent                    |
        | order     | externallyIdempotent(by: key) |
        | buy       | nonIdempotent                 |

    Scenario: Nothing is said if no call's effect is known
      Given the Swift file:
        """swift
        func open() { prepare(); show(door) }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect | depth | rests on |
        | open     | none   |       |          |

    # Should a call nothing is known about keep the function from being idempotent?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/91
    @undecided
    Scenario: A call nothing is known about is left out
      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        func settle() {}

        func finish() { settle(); launch() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect     |
        | settle   | none       |
        | finish   | idempotent |

  Rule: A function is pure only if nothing in it says otherwise

    Scenario: A function that also prints or changes state isn't pure
      Given the Swift file:
        """swift
        /// @lint.effect pure
        func double(_ number: Int) -> Int { number * 2 }

        func report() { print(double(2)) }
        func count() { total += double(2) }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | double   | none   |
        | report   | none   |
        | count    | none   |

    Scenario: One call nothing is known about is enough
      Known calls that aren't pure still give the function their effect.

      Given the Swift file:
        """swift
        /// @lint.effect pure
        func double(_ number: Int) -> Int { number * 2 }
        /// @lint.effect observational
        func note() {}

        func open() { double(2); launch() }
        func watch() { double(2); note(); launch() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | double   | none          |
        | note     | none          |
        | open     | none          |
        | watch    | observational |

    Scenario: A function can change its own variables, but not what it was given
      Given the Swift file:
        """swift
        /// @lint.effect pure
        func double(_ number: Int) -> Int { number * 2 }

        func sum() -> Int { var total = 0; total += double(2); return total }
        func add(to total: inout Int) { total += double(2) }
        func rename(_ note: Note) { note.size = double(2) }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | double   | none   |
        | sum      | pure   |
        | add      | none   |
        | rename   | none   |

    Scenario: What keeps PurityInferrer from calling it pure counts here too
      Given the Swift file:
        """swift
        /// @lint.effect pure
        func double(_ number: Int) -> Int { number * 2 }

        func age() -> Int { double(Date.now.hashValue) }
        func force(_ number: Int?) -> Int { double(number!) }
        func check(_ number: Int) throws -> Int { double(number) }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | double   | none   |
        | age      | none   |
        | force    | none   |
        | check    | none   |

    Scenario: Every function with the same name has to be pure
      A call to size() could be to either of them, also when they are in different files. It could also be to one with
      other labels, as a default value or a trailing closure needs none.

      Given the Swift file:
        """swift
        /// @lint.effect pure
        func double(_ number: Int) -> Int { number * 2 }

        struct Box {
            func size() -> Int { double(2) }
            func weight() -> Int { double(3) }
            func height() -> Int { double(5) }
        }
        """
      And another Swift file:
        """swift
        struct Page {
            func size() -> Int { print("x"); return 1 }
            func weight() -> Int { double(4) }
            func height(folded: Bool = false) -> Int { launch() }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | double   | none   |
        | size     | none   |
        | weight   | pure   |
        | height   | none   |
        | size     | none   |
        | weight   | pure   |
        | height   | none   |

  Rule: An effect that was declared comes before a guess

    Scenario: What the author wrote about a function stands
      Its body isn't looked at, and a call to it has the effect it declares, whatever its name.

      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        func sendOnce() { charge() }
        /// @lint.effect non_idempotent
        func charge() {}

        func close() { sendOnce() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect     | rests on     |
        | sendOnce | none       |              |
        | charge   | none       |              |
        | close    | idempotent | declarations |

    Scenario: Otherwise a call is guessed as in call-sites/, and the answer says so
      With a declared call and a guessed one that are equally unsafe, the declared one is enough. A guess about a safer
      call changes nothing.

      Given the Swift file:
        """swift
        import Fluent

        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect observational
        func note() {}

        func mail() { mailer.send(letter) }
        func keep() { user.save(on: db) }
        func mailAndNote() { mailer.send(letter); note() }
        func mailAndCharge() { mailer.send(letter); charge() }
        func logAndCharge() { logger.info("x"); charge() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function      | effect        | depth | rests on     |
        | charge        | none          |       |              |
        | note          | none          |       |              |
        | mail          | nonIdempotent | 1     | a guess      |
        | keep          | nonIdempotent | 1     | a guess      |
        | mailAndNote   | nonIdempotent | 1     | a guess      |
        | mailAndCharge | nonIdempotent | 1     | declarations |
        | logAndCharge  | nonIdempotent | 1     | declarations |

    # Should inference leave such a function alone, and calls to it?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/94
    @undecided
    Scenario: A function whose author says its effect is unknown is like one that says nothing
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect unknown
        func sync() { charge() }
        /// @lint.effect unknown
        func sendAll() {}

        func close() { sendAll() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        | rests on     |
        | charge   | none          |              |
        | sync     | nonIdempotent | declarations |
        | sendAll  | none          |              |
        | close    | nonIdempotent | a guess      |

  Rule: Functions with the same name and labels are taken for one

    Scenario: Several bodies give the most unsafe effect of any
      A call doesn't show the type it is on, so finish() could be either of them.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect observational
        func note() {}

        struct Order {
            func finish() { charge() }
            func cancel() { mailer.send(letter) }
        }
        """
      And another Swift file:
        """swift
        struct Report {
            func finish() { logger.info("x") }
            func cancel() { charge() }
        }
        struct Trip { func finish(late: Bool) { note() } }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        | rests on     |
        | charge   | none          |              |
        | note     | none          |              |
        | finish   | nonIdempotent | declarations |
        | cancel   | nonIdempotent | declarations |
        | finish   | nonIdempotent | declarations |
        | cancel   | nonIdempotent | declarations |
        | finish   | observational | declarations |

    Scenario: Also when they are in the same file
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect observational
        func note() {}

        struct Order { func finish() { charge() } }
        struct Report { func finish() { note() } }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | note     | none          |
        | finish   | nonIdempotent |
        | finish   | nonIdempotent |

    # Cash.pay charges a card, so finish isn't safe to run twice. Should its body count too? See shared-names.feature.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/132
    @undecided
    Scenario: If only one is declared, what it declares goes for all
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        struct Card {
            /// @lint.effect idempotent
            func pay() {}
        }
        struct Cash {
            func pay() { charge() }
        }
        func finish() { cash.pay() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect     |
        | charge   | none       |
        | pay      | none       |
        | pay      | none       |
        | finish   | idempotent |

    Scenario: If their authors declare different effects, a call to them says nothing
      Not even a guess from the name. Their own bodies aren't looked at, as the authors have spoken.

      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect non_idempotent
            func send() { mailer.post(letter) }
            /// @lint.effect non_idempotent
            let stop: () -> Void = { mailer.post(letter) }
        }
        struct Note {
            /// @lint.effect idempotent
            func send() { mailer.post(letter) }
            /// @lint.effect idempotent
            let stop: () -> Void = { mailer.post(letter) }
        }
        func finish() { card.send() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | send     | none   |
        | stop     | none   |
        | send     | none   |
        | stop     | none   |
        | finish   | none   |

    Scenario: If they declare the same effect, a call has that effect
      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect non_idempotent
            func pay() {}
        }
        struct Cash {
            /// @lint.effect non_idempotent
            func pay() {}
        }
        func finish() { card.pay() }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | pay      | none          |
        | pay      | none          |
        | finish   | nonIdempotent |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/43
    @wip
    Scenario: A body doesn't settle what two authors disagree about
      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect non_idempotent
            func pay() {}
        }
        struct Cash {
            /// @lint.effect idempotent
            func pay() {}
        }
        struct Voucher {
            func pay() { mailer.send(letter) }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | pay      | none   |
        | pay      | none   |
        | pay      | none   |
