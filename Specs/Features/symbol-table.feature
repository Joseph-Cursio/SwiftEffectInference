Feature: Finding the function behind a call
  An author declares a function's effect where the function is, and a call to it is somewhere else, often in another
  file. EffectSymbolTable collects what the authors of all files declared, and says which declared effect a call has.

  It reads only the code's text, so it doesn't know the type a call is on. What it goes by is the function's name and
  the labels of its arguments: pay(amount:) for a function that is called as pay(amount: 1).

  Where that could be more than one function, and they have different effects, it says nothing. A wrong effect is worse
  than none.

  Rule: Every function that declares an effect is in the table

    Scenario: Functions, methods and protocol requirements, by name and labels
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func pay(_ amount: Int, to shop: Shop, note: String) {}

        struct Shop {
            /// @lint.effect idempotent
            func close() {}
            /// @lint.effect observational
            static func count() -> Int { 1 }
            func open() {}
        }
        """
      And another Swift file:
        """swift
        protocol Card {
            @NonIdempotent func charge()
            /// @lint.effect idempotent
            func `repeat`()
        }
        """
      When the symbol table is built
      Then the symbol table has:
        | signature       | effect        | source   |
        | charge()        | nonIdempotent | declared |
        | close()         | idempotent    | declared |
        | count()         | observational | declared |
        | pay(_:to:note:) | nonIdempotent | declared |
        | repeat()        | idempotent    | declared |

    Scenario: Closures that are called by name
      Its type or its parameters have to be written out. A name after an underscore counts as a label, because macros
      such as @DependencyClient make a method with that label.

      Given the Swift file:
        """swift
        struct Client {
            /// @lint.effect idempotent
            var load: () -> Void
            /// @lint.effect idempotent
            var find: (Int) -> Void
            /// @lint.effect idempotent
            var search: @MainActor @Sendable (_ query: String, Int) async throws -> Bool
            /// @lint.effect idempotent
            let show = { (page: Int, size: Int) in }
            /// @lint.effect idempotent
            let hide = { page, size in }
            /// @lint.effect idempotent
            let double = { $0 * 2 }
            /// @lint.effect idempotent
            var onClose: (() -> Void)?
            /// @lint.effect idempotent
            var handler: Handler
        }
        """
      When the symbol table is built
      Then the symbol table has:
        | signature        | effect     |
        | find(_:)         | idempotent |
        | hide(_:_:)       | idempotent |
        | load()           | idempotent |
        | search(query:_:) | idempotent |
        | show(_:_:)       | idempotent |

    Scenario: Not one inside a closure, which nothing outside can call
      Nor a closure in a local variable.

      Given the Swift file:
        """swift
        let plan = {
            /// @lint.effect non_idempotent
            func step() {}
            /// @lint.effect non_idempotent
            let turn: () -> Void = {}
        }
        func walk() {
            /// @lint.effect non_idempotent
            let jump: () -> Void = {}
        }
        """
      When the symbol table is built
      Then the symbol table has:
        | signature | effect |

    # Nothing outside plan can call step either. Should it be left out too?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/100
    @undecided
    Scenario: A function inside a function is in the table
      Given the Swift file:
        """swift
        func plan() {
            /// @lint.effect non_idempotent
            func step() {}
        }
        """
      When the symbol table is built
      Then the symbol table has:
        | signature | effect        |
        | step()    | nonIdempotent |

  Rule: A call finds its function by name and labels

    Scenario: Whatever it is called on
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func pay(amount: Int) {}
        """
      And another Swift file:
        """swift
        pay(amount: 1)
        `pay`(amount: 1)
        card.pay(amount: 1)
        self.shop.card?.pay(amount: 1)
        cards[0].pay(amount: 1)
        pay(1)
        pay(sum: 1)
        pay()
        payAll(amount: 1)
        payments[0](1)
        """
      When the symbol table is built
      Then the calls find:
        | call                           | effect        | declaration  |
        | pay(amount: 1)                 | nonIdempotent | pay(amount:) |
        | `pay`(amount: 1)               | nonIdempotent | pay(amount:) |
        | card.pay(amount: 1)            | nonIdempotent | pay(amount:) |
        | self.shop.card?.pay(amount: 1) | nonIdempotent | pay(amount:) |
        | cards[0].pay(amount: 1)        | nonIdempotent | pay(amount:) |
        | pay(1)                         | none          | none         |
        | pay(sum: 1)                    | none          | none         |
        | pay()                          | none          | none         |
        | payAll(amount: 1)              | none          | none         |
        | payments[0](1)                 | none          | none         |

    Scenario: A call can leave out what has a default value
      The arguments it does write have to be in the order of the function's, as Swift asks.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func pay(amount: Int, later: Bool = false, note: String = "") {}

        pay(amount: 1)
        pay(amount: 1, later: true)
        pay(amount: 1, note: "x")
        pay(amount: 1, later: true, note: "x")
        pay(amount: 1, note: "x", later: true)
        pay(later: true)
        """
      When the symbol table is built
      Then the calls find:
        | call                                   | effect        | declaration             |
        | pay(amount: 1)                         | nonIdempotent | pay(amount:later:note:) |
        | pay(amount: 1, later: true)            | nonIdempotent | pay(amount:later:note:) |
        | pay(amount: 1, note: "x")              | nonIdempotent | pay(amount:later:note:) |
        | pay(amount: 1, later: true, note: "x") | nonIdempotent | pay(amount:later:note:) |
        | pay(amount: 1, note: "x", later: true) | none          | none                    |
        | pay(later: true)                       | none          | none                    |

    Scenario: It can give a parameter with three dots several values, or none
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func publish(events: String..., to place: Int) {}

        publish(events: "a", to: 1)
        publish(events: "a", "b", "c", to: 1)
        publish(to: 1)
        publish(events: "a", "b")
        """
      When the symbol table is built
      Then the calls find:
        | call                                  | effect        | declaration         |
        | publish(events: "a", to: 1)           | nonIdempotent | publish(events:to:) |
        | publish(events: "a", "b", "c", to: 1) | nonIdempotent | publish(events:to:) |
        | publish(to: 1)                        | nonIdempotent | publish(events:to:) |
        | publish(events: "a", "b")             | none          | none                |

    Scenario: A closure after the call has no label, and the closures after it do
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func run(_ body: () -> Void) {}
        /// @lint.effect non_idempotent
        func retry(count: Int = 1, operation: () -> Void) {}
        /// @lint.effect non_idempotent
        func load(onSuccess: () -> Void, onFailure: () -> Void) {}

        run { }
        retry { }
        retry(count: 3) { }
        retry(times: 3) { }
        load { } onFailure: { }
        load { } onCancel: { }
        load { }
        load(onSuccess: { }) { }
        """
      When the symbol table is built
      Then the calls find:
        | call                     | effect        | declaration                |
        | run { }                  | nonIdempotent | run(_:)                    |
        | retry { }                | nonIdempotent | retry(count:operation:)    |
        | retry(count: 3) { }      | nonIdempotent | retry(count:operation:)    |
        | retry(times: 3) { }      | none          | none                       |
        | load { } onFailure: { }  | nonIdempotent | load(onSuccess:onFailure:) |
        | load { } onCancel: { }   | none          | none                       |
        | load { }                 | none          | none                       |
        | load(onSuccess: { }) { } | nonIdempotent | load(onSuccess:onFailure:) |

    Scenario: The closure can come before parameters with a default value
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func retry(operation: () -> Void, delay: Int = 0) {}
        /// @lint.effect non_idempotent
        func fetch(onSuccess: () -> Void, onProgress: () -> Void = {}, onFailure: () -> Void) {}

        retry { }
        fetch { } onFailure: { }
        """
      When the symbol table is built
      Then the calls find:
        | call                     | effect        | declaration                            |
        | retry { }                | nonIdempotent | retry(operation:delay:)                |
        | fetch { } onFailure: { } | nonIdempotent | fetch(onSuccess:onProgress:onFailure:) |

  Rule: Functions with the same name and labels need the same effect

    Scenario: Those that agree count as one, and those that don't have no effect
      A function that declares nothing changes nothing.

      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect non_idempotent
            func pay() {}
            /// @lint.effect non_idempotent
            func cancel() {}
            /// @lint.effect non_idempotent
            func check() {}
        }
        """
      And another Swift file:
        """swift
        struct Cash {
            /// @lint.effect non_idempotent
            func pay() {}
            /// @lint.effect idempotent
            func cancel() {}
            func check() {}
        }
        struct Voucher {
            /// @lint.effect idempotent
            func cancel() {}
        }

        card.pay()
        card.cancel()
        card.check()
        """
      When the symbol table is built
      Then the symbol table has:
        | signature | effect        |
        | check()   | nonIdempotent |
        | pay()     | nonIdempotent |
      And the calls find:
        | call          | effect        |
        | card.pay()    | nonIdempotent |
        | card.cancel() | none          |
        | card.check()  | nonIdempotent |

    Scenario: Those that agree also count as one for a closure after the call
      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect idempotent
            func run(_ body: () -> Void) {}
        }
        struct Cash {
            /// @lint.effect idempotent
            func run(_ body: () -> Void) {}
        }

        card.run({ })
        card.run { }
        """
      When the symbol table is built
      Then the calls find:
        | call          | effect     |
        | card.run({ }) | idempotent |
        | card.run { }  | idempotent |

    # Should the one that names no key agree with the other?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/79
    @undecided
    Scenario: Effects with a different key don't agree
      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect externally_idempotent(by: key)
            func pay(key: String) {}
        }
        struct Cash {
            /// @lint.effect externally_idempotent
            func pay(key: String) {}
        }

        card.pay(key: "a")
        """
      When the symbol table is built
      Then the calls find:
        | call               | effect |
        | card.pay(key: "a") | none   |

  Rule: Of several functions a call could reach, the one that fits exactly counts

    Scenario: Swift prefers it to one with a default value
      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        func save(note: String) {}
        /// @lint.effect non_idempotent
        func save(note: String, force: Bool = false) {}

        save(note: "a")
        save(note: "a", force: true)
        """
      When the symbol table is built
      Then the calls find:
        | call                         | effect        |
        | save(note: "a")              | idempotent    |
        | save(note: "a", force: true) | nonIdempotent |

    Scenario Outline: With a closure after the call, <case>
      The closure's label isn't written, so no function fits exactly. All those count that have a parameter that can take a closure.

      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        func run(later: Bool = false, action: () -> Void) {}
        /// @lint.effect non_idempotent
        func <other> {}

        run { }
        """
      When the symbol table is built
      Then the calls find:
        | call    | effect   | declaration   |
        | run { } | <effect> | <declaration> |

      Examples:
        | case                                         | other                | effect     | declaration        |
        | it can't be the function that takes a number | run(_ count: Int)    | idempotent | run(later:action:) |
        | it can be either of two that take a closure  | run(job: () -> Void) | none       | none               |

    Scenario: If none does, all that fit need the same effect
      In that case the effect is known, but not which function it is.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func send(to: String, copy: String = "") {}
        /// @lint.effect non_idempotent
        func send(to: String, reply: String = "") {}
        /// @lint.effect non_idempotent
        func pay(amount: Int, later: Bool = false) {}
        /// @lint.effect idempotent
        func pay(amount: Int, code: Int = 0) {}

        send(to: "a")
        pay(amount: 1)
        pay(amount: 1, code: 2)
        """
      When the symbol table is built
      Then the calls find:
        | call                    | effect        | declaration       |
        | send(to: "a")           | nonIdempotent | none              |
        | pay(amount: 1)          | none          | none              |
        | pay(amount: 1, code: 2) | idempotent    | pay(amount:code:) |

    Scenario: Functions whose authors disagree still count among those that fit
      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect idempotent
            func pay(amount: Int, later: Bool = false) {}
        }
        struct Cash {
            /// @lint.effect non_idempotent
            func pay(amount: Int, later: Bool = false) {}
        }
        struct Voucher {
            /// @lint.effect idempotent
            func pay(amount: Int, code: Int = 0) {}
        }

        cash.pay(amount: 1)
        """
      When the symbol table is built
      Then the calls find:
        | call                | effect |
        | cash.pay(amount: 1) | none   |

    Scenario: One that fits exactly counts even if it declares nothing
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func save(note: String, force: Bool = false) {}
        func save(note: String) {}

        save(note: "a")
        save(note: "a", force: true)
        """
      When the symbol table is built
      Then the calls find:
        | call                         | effect        | declaration       |
        | save(note: "a")              | none          | none              |
        | save(note: "a", force: true) | nonIdempotent | save(note:force:) |

    Scenario Outline: The function is known when <case>
      Given the Swift file:
        """swift
        struct Card {
            /// @lint.effect idempotent
            func save(note: String) {}
        }
        struct Cash {
            /// @lint.effect idempotent
            func <other> {}
        }

        card.save(note: "a")
        """
      When the symbol table is built
      Then the calls find:
        | call                 | effect     | declaration |
        | card.save(note: "a") | idempotent | save(note:) |

      Examples:
        | case                              | other                                   |
        | one fits exactly                  | save(note: String, force: Bool = false) |
        | two have the same name and labels | save(note: String)                      |

  Rule: The table says where an effect comes from

    Scenario: An author, or a function's body
      What an author declared comes first. The features in bodies/ are about the effects from bodies, which the table
      has only once they are asked for. It never guesses from a name.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect idempotent
        func settle() { charge() }

        func pay() { charge() }
        func order() { pay() }
        func `repeat`() { charge() }
        func send() {}
        """
      When the symbol table is built
      Then the symbol table has:
        | signature | effect        | source   |
        | charge()  | nonIdempotent | declared |
        | settle()  | idempotent    | declared |
      When effects are followed from function to function
      Then the symbol table has:
        | signature | effect        | source            |
        | charge()  | nonIdempotent | declared          |
        | order()   | nonIdempotent | its body, depth 2 |
        | pay()     | nonIdempotent | its body, depth 1 |
        | repeat()  | nonIdempotent | its body, depth 1 |
        | settle()  | idempotent    | declared          |

    Scenario: A call finds only what an author declared
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        func pay() { charge() }
        func order() { pay() }
        """
      When effects are followed from function to function
      Then the calls find:
        | call     | effect        | declaration |
        | charge() | nonIdempotent | charge()    |
        | pay()    | none          | none        |
