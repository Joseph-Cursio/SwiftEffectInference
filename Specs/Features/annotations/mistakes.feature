Feature: Mistakes in an annotation
  An author who writes /// @lint.effect non_idempotent warns that a function mustn't run twice. If the line has a slip
  in it, such as a hyphen for the underscore, the library can't read it and doesn't say so. The function is then judged
  as if nobody had warned about it, and can even come out as safe.

  A tool that reads annotations can find some of these mistakes itself, and tell the author.

  Rule: An annotation that can't be read counts as if it weren't there

    Scenario: A hyphen, a capital, quotes, or a colon after the tag
      The colon is only understood after the word.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect non-idempotent
        func hyphen() {}
        /// @lint.effect nonIdempotent
        func camelCase() {}
        /// @lint.effect "non_idempotent"
        func quotes() {}
        /// @lint.effect: non_idempotent
        func colon() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect        | unknown |
        | charge      | nonIdempotent | no      |
        | hyphen      | none          | no      |
        | camelCase   | none          | no      |
        | quotes      | none          | no      |
        | colon       | none          | no      |

    # Should a function be judged from its body when its author wrote something that can't be read? Here refund and
    # payOut come out as observational, which means harmless, because writing to the log is the only thing that is
    # recognised in them. The author had said the opposite, and nothing tells anyone that the line was dropped:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/117
    @undecided
    Scenario: A function that its author called unsafe can come out as safe
      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge(order: Order) { logger.info("charging"); bank.transfer(order.price) }
        /// @lint.effect non-idempotent
        func refund(order: Order) { logger.info("refunding"); bank.transfer(order.price) }
        /// @lint.effect: non_idempotent
        func payOut(order: Order) { logger.info("paying out"); bank.transfer(order.price) }
        """
      When the effect of every function is inferred from its body
      Then the symbol table has:
        | signature      | effect        | source            |
        | charge(order:) | nonIdempotent | declared          |
        | payOut(order:) | observational | its body, depth 1 |
        | refund(order:) | observational | its body, depth 1 |

  Rule: A doc comment and an attribute that disagree count as if neither were there

    # Should the less safe of the two count, or nothing at all be said about charge? attributes.feature shows that the
    # two cancel each other out. After that the body is all there is to go by, so charge and its caller come out as
    # observational, which means harmless, although one of the two annotations says that charge is unsafe:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/117
    @undecided
    Scenario: The function can come out as safe, and so can its caller
      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        @NonIdempotent func charge(order: Order) { logger.info("charging"); bank.transfer(order.price) }

        func checkOut(order: Order) { charge(order: order) }
        """
      When effects are followed from function to function
      Then the symbol table has:
        | signature        | effect        | source            |
        | charge(order:)   | observational | its body, depth 1 |
        | checkOut(order:) | observational | its body, depth 2 |

  Rule: A tool can compare the word that was written with the effect that was read

    Scenario: A word without an effect is a mistake, unless the word is unknown
      It is either misspelled, as for refund, or contradicted by an attribute, as for transfer. plain has no word, so
      there is nothing to report.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func charge() {}
        /// @lint.effect non-idempotent
        func refund() {}
        /// @lint.effect idempotent
        @NonIdempotent func transfer() {}
        /// @lint.effect unknown
        func sync() {}
        func plain() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect        | unknown |
        | charge      | nonIdempotent | no      |
        | refund      | none          | no      |
        | transfer    | none          | no      |
        | sync        | none          | yes     |
        | plain       | none          | no      |
      When the doc comments are read
      Then the first word after "@lint.effect" is:
        | declaration | word           |
        | charge      | non_idempotent |
        | refund      | non-idempotent |
        | transfer    | idempotent     |
        | sync        | unknown        |
        | plain       |                |

    Scenario: A colon after the tag, a misspelled tag and a misspelled attribute look like no annotation at all
      To find the first two, a tool has to search the lines of the comment itself. The compiler finds the third, in a
      project that has the attributes.

      Given the Swift file:
        """swift
        /// @lint.effect: non_idempotent
        func refund() {}
        /// @lint.efect non_idempotent
        func charge() {}
        @NonIdempotant func transfer() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect | unknown |
        | refund      | none   | no      |
        | charge      | none   | no      |
        | transfer    | none   | no      |
      When the doc comments are read
      Then the first word after "@lint.effect" is:
        | declaration | word |
        | refund      |      |
        | charge      |      |
        | transfer    |      |
