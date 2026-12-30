Feature: Which calls count towards a function's effect
  A function whose author declared no effect gets one from its body: from the calls it makes. This feature is about
  which calls those are. What they add up to is in combining.feature.

  EffectSymbolTable goes through the files, and BodyEffectInferrer looks at each body. Closures that a let or var holds
  are looked at too, as they can be called by name like a function.

  Every example charges a card, which is nonIdempotent, in a different place.

  Rule: Every call in the body counts, wherever it stands

    Scenario: In a condition, a string, a defer or a loop
      Whether it runs each time isn't worked out.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() -> Int { 1 }

        func direct() { charge() }
        func perhaps() { if isOpen { charge() } }
        func text() -> String { "Paid \(charge())" }
        func last() { defer { charge() } }
        func argument() { show(charge()) }
        func logged() { logger.info("Paid \(charge())") }
        func chained() { charge().description }
        func child() async { async let amount = charge() }
        func nothing() {}
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | direct   | nonIdempotent |
        | perhaps  | nonIdempotent |
        | text     | nonIdempotent |
        | last     | nonIdempotent |
        | argument | nonIdempotent |
        | logged   | nonIdempotent |
        | chained  | nonIdempotent |
        | child    | nonIdempotent |
        | nothing  | none          |

    Scenario: What runs without a call in the body doesn't count
      Calling plan() again runs its default value again, and reading cart.total runs a getter, but the bodies show no
      call of charge.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() -> Int { 1 }

        struct Cart {
            var total: Int { charge() }
            init() { charge() }
        }
        func plan(amount: Int = charge()) {}
        func read() { show(cart.total) }
        func make() { Cart() }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect |
        | charge   | none   |
        | plan     | none   |
        | read     | none   |
        | make     | none   |

    # The two ways of writing it do the same, but only the closure is seen. So billAndNote seems only to take a note.
    # Should a function that is passed on by its name count like a call of it?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/128
    @undecided
    Scenario: A function passed on by its name isn't followed, though the same call in a closure is
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge(_ order: Order) {}
        /// @lint.effect observational
        func note() {}

        func billEach() { orders.forEach { order in charge(order) } }
        func billAll() { orders.forEach(charge) }
        func billAndNote() { note(); orders.forEach(charge) }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function    | effect        |
        | charge      | none          |
        | note        | none          |
        | billEach    | nonIdempotent |
        | billAll     | none          |
        | billAndNote | observational |

  Rule: A closure in the body is part of it, unless it starts a task

    Scenario: Closures that count
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func all() { items.forEach { charge() } }
        func kept() { let later = { charge() } }
        func labelled() { run(task: { charge() }) }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | all      | nonIdempotent |
        | kept     | nonIdempotent |
        | later    | none          |
        | labelled | nonIdempotent |

    Scenario: Closures that start a task don't
      A task can be repeated or cancelled apart from the function that started it. The call's other arguments still
      count.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() -> Int { 1 }

        func plain() { Task { charge() } }
        func argument() { Task(operation: { charge() }) }
        func inner() { Task { items.forEach { charge() } } }
        func detached() { Task.detached { charge() } }
        func group() { withTaskGroup(of: Void.self) { group in charge() } }
        func throwing() { withThrowingTaskGroup(of: Void.self) { group in charge() } }
        func discarding() { withDiscardingTaskGroup { group in charge() } }
        func both() { withThrowingDiscardingTaskGroup { group in charge() } }
        func view() { text.task { charge() } }
        func other() { Task(priority: pick(charge())) { save() } }
        func chosen() { Task(priority: pick { charge() }) { save() } }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function   | effect        |
        | charge     | none          |
        | plain      | none          |
        | argument   | none          |
        | inner      | none          |
        | detached   | none          |
        | group      | none          |
        | throwing   | none          |
        | discarding | none          |
        | both       | none          |
        | view       | none          |
        | other      | nonIdempotent |
        | chosen     | nonIdempotent |

    Scenario: Other spellings of a task don't count either
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func spelled() { Task.init { charge() } }
        func typed() { Task<Void, Never> { charge() } }
        func immediate() { Task.immediate { charge() } }
        func other() { Report.init { charge() } }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function  | effect        |
        | charge    | none          |
        | spelled   | none          |
        | typed     | none          |
        | immediate | none          |
        | other     | nonIdempotent |

    # Should these be left out like Task { }? And withTaskGroup, which waits for its tasks, counted?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93
    @undecided
    Scenario: Other closures that run later count
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func queue() { DispatchQueue.main.async { charge() } }
        func appear() { text.onAppear { charge() } }
        func timer() { Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in charge() } }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | queue    | nonIdempotent |
        | appear   | nonIdempotent |
        | timer    | nonIdempotent |

  Rule: A function inside another is judged by itself

    Scenario: The outer function only has the calls it makes itself
      A type's methods are the same, wherever the type is.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func outer() {
            func inner() { charge() }
        }
        func planner() {
            struct Step {
                func run() { charge() }
            }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | outer    | none          |
        | inner    | nonIdempotent |
        | planner  | none          |
        | run      | nonIdempotent |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/90
    @wip
    Scenario: So is a type's initializer
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func planner() {
            struct Step {
                init() { charge() }
            }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | charge   | none   |
        | planner  | none   |

  Rule: A closure that other code can call by name is judged like a function

    Scenario: A global or a property, if it says what it takes
      Without a type or a list of parameters, nothing says how short is called.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        let global: () -> Void = { charge() }
        struct Shop {
            let stored: () -> Void = { charge() }
            static let shared: () -> Void = { charge() }
            lazy var late: (Int) -> Void = { _ in charge() }
            let listed = { (amount: Int) in charge() }
            let short = { charge() }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | global   | nonIdempotent |
        | stored   | nonIdempotent |
        | shared   | nonIdempotent |
        | late     | nonIdempotent |
        | listed   | nonIdempotent |
        | short    | none          |

    Scenario: Not one in a local variable, which no other code can call
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        func run() {
            let first = { (amount: Int) in charge() }
        }
        final class Shop {
            init() {
                let second = { (amount: Int) in charge() }
            }
            deinit {
                let third = { (amount: Int) in charge() }
            }
            var total: Int {
                get {
                    let fourth = { (amount: Int) in charge() }
                    return 1
                }
            }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect        |
        | charge   | none          |
        | run      | nonIdempotent |
        | first    | none          |
        | second   | none          |
        | third    | none          |
        | fourth   | none          |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/89
    @wip
    Scenario: Nor one in a getter written without get
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}

        struct Shop {
            var total: Int {
                let adjust = { (amount: Int) in charge() }
                return 1
            }
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function | effect |
        | charge   | none   |
        | adjust   | none   |
