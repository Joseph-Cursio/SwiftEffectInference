Feature: Claims that aren't effects
  An author can say two more things about a function, each with an attribute or a line in its doc comment. Neither has a
  place in the order of the effects, so EffectAnnotationParser answers for each on its own:

  - unknown: the author can't say what the effect is, usually because the function calls code they can't see. That isn't
    the same as saying nothing, nor as nonIdempotent, which says that running it twice does make a difference.
  - clock-deterministic: an async function's result depends only on its arguments, one of which is the clock. Its timing
    can be tested with a clock that the test controls.

  Rule: An author can say that the effect is unknown

    Scenario: With @EffectUnknown or /// @lint.effect unknown
      A consumer that only asks for the effect gets none, as for a function that says nothing or misspells it. The
      unknown column tells them apart.

      Given the Swift file:
        """swift
        @EffectUnknown func sync() {}
        /// @lint.effect unknown
        func upload() {}
        @EffectUnknown let handler = { vendor.call() }
        func plain() {}
        /// @lint.effect unknwon
        func misspelled() {}
        /// @lint.effect non_idempotent
        func send() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect        | unknown |
        | sync        | none          | yes     |
        | upload      | none          | yes     |
        | handler     | none          | yes     |
        | plain       | none          | no      |
        | misspelled  | none          | no      |
        | send        | nonIdempotent | no      |

    # Should an effect and unknown on one declaration count as a disagreement, and declare no effect?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/79
    @undecided
    Scenario: Beside an effect, both are read
      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        @EffectUnknown func save() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect     | unknown |
        | save        | idempotent | yes     |

  Rule: An author can say that only the clock decides an async function's timing

    Scenario: With @ClockDeterministic or /// @lint.determinism clock_deterministic
      Given the Swift file:
        """swift
        @ClockDeterministic func debounce(clock: some Clock) async {}
        /// @lint.determinism clock_deterministic
        func throttle(clock: some Clock) async {}
        @ClockDeterministic let tick = { (clock: TestClock) async in await clock.advance() }
        func fetch() async {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | clock-deterministic |
        | debounce    | yes                 |
        | throttle    | yes                 |
        | tick        | yes                 |
        | fetch       | no                  |

    Scenario: It says nothing about the effect, so a function can declare both
      Given the Swift file:
        """swift
        @ClockDeterministic func debounce(clock: some Clock) async {}
        /// @lint.determinism clock_deterministic
        /// @lint.effect idempotent
        func save(clock: some Clock) async {}
        @ClockDeterministic @EffectUnknown func sync(clock: some Clock) async {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect     | unknown | clock-deterministic |
        | debounce    | none       | no      | yes                 |
        | save        | idempotent | no      | yes                 |
        | sync        | none       | yes     | yes                 |

  Rule: Each claim has its own word after its own mark

    Scenario: A word after the wrong mark says nothing
      Given the Swift file:
        """swift
        /// @lint.determinism unknown
        func sync() async {}
        /// @lint.effect clock_deterministic
        func debounce() async {}
        /// @lint.determinism idempotent
        func save() async {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect | unknown | clock-deterministic |
        | sync        | none   | no      | no                  |
        | debounce    | none   | no      | no                  |
        | save        | none   | no      | no                  |

    Scenario: A project's own attribute names don't change these two
      Given the attributes that declare an effect are:
        | attribute | effect     |
        | Retryable | idempotent |
      And the Swift file:
        """swift
        @EffectUnknown func sync() {}
        @ClockDeterministic func debounce() async {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | unknown | clock-deterministic |
        | sync        | yes     | no                  |
        | debounce    | no      | yes                 |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/78
    @wip
    Scenario: With the module's name in front
      Given the Swift file:
        """swift
        @SwiftIdempotency.EffectUnknown func sync() {}
        @SwiftIdempotency.ClockDeterministic func debounce() async {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | unknown | clock-deterministic |
        | sync        | yes     | no                  |
        | debounce    | no      | yes                 |
