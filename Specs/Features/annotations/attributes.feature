Feature: Declaring an effect with an attribute
  SwiftIdempotency has an attribute for each effect: @Idempotent above a function says what /// @lint.effect idempotent
  says in its doc comment, and the compiler checks its spelling. EffectAnnotationParser reads both ways, so a project
  can mix them.

  It goes by the attribute's name alone, so SwiftIdempotency needn't be there when the code is read. As with a doc
  comment, it doesn't check the claim against the code.

  Rule: Each effect has an attribute

    Scenario: The five attributes, on functions and on variables
      An effect on a variable is for one that holds a closure, or a computed property.

      Given the Swift file:
        """swift
        @Pure var total: Int { 1 }
        @Observational func log() {}
        @Idempotent let save = { store.write() }
        @ExternallyIdempotent func charge() {}
        @NonIdempotent func send() {}
        @MainActor @discardableResult @Idempotent() public func update() -> Int { 1 }
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect               |
        | total       | pure                 |
        | log         | observational        |
        | save        | idempotent           |
        | charge      | externallyIdempotent |
        | send        | nonIdempotent        |
        | update      | idempotent           |

    Scenario: Only by its exact name
      IdempotencyTests is SwiftIdempotency's too, and declares no effect.

      Given the Swift file:
        """swift
        @idempotent func lowerCase() {}
        @Idempotant func misspelled() {}
        @IdempotencyTests func tests() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect |
        | lowerCase   | none   |
        | misspelled  | none   |
        | tests       | none   |

    Scenario: With its module's name in front
      Any module's will do, as the short form doesn't say which one it is from.

      Given the Swift file:
        """swift
        @SwiftIdempotency.Idempotent func save() {}
        @SwiftIdempotency::Idempotent func update() {}
        @OurMarkers.Idempotent func replace() {}
        @Idempotent.Marker func send() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect     |
        | save        | idempotent |
        | update      | idempotent |
        | replace     | idempotent |
        | send        | none       |

    # Should two that disagree declare nothing, as an attribute and a comment that disagree do?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/79
    @undecided
    Scenario: Of two attributes that disagree, the first is read
      Given the Swift file:
        """swift
        @Idempotent @NonIdempotent func save() {}
        @NonIdempotent @Idempotent func send() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect        |
        | save        | idempotent    |
        | send        | nonIdempotent |

  Rule: @ExternallyIdempotent can name the parameter that takes the key

    Scenario: As a string after by:
      Only the text in the code can be read, so a name held in a constant isn't known, nor one that is put together.

      Given the Swift file:
        """swift
        @ExternallyIdempotent(by: "token") func charge(token: String) {}
        @ExternallyIdempotent(by: "") func empty(token: String) {}
        @ExternallyIdempotent(by: name) func constant(token: String) {}
        @ExternallyIdempotent(by: "\(prefix)Token") func assembled(token: String) {}
        @ExternallyIdempotent("token") func unlabelled(token: String) {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect                          |
        | charge      | externallyIdempotent(by: token) |
        | empty       | externallyIdempotent            |
        | constant    | externallyIdempotent            |
        | assembled   | externallyIdempotent            |
        | unlabelled  | externallyIdempotent            |

  Rule: A declaration with both an attribute and a doc comment has an effect only if they agree

    Scenario: If they disagree, neither is taken, not even the less safe one
      There is no telling which one the author meant.

      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        @Idempotent func agree() {}
        /// @lint.effect idempotent
        @NonIdempotent func disagree() {}
        /// @lint.effect externally_idempotent(by: token)
        @ExternallyIdempotent(by: "token") func sameKey(token: String) {}
        /// @lint.effect externally_idempotent(by: token)
        @ExternallyIdempotent(by: "request") func otherKey(token: String, request: String) {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect                          |
        | agree       | idempotent                      |
        | disagree    | none                            |
        | sameKey     | externallyIdempotent(by: token) |
        | otherKey    | none                            |

    Scenario: A comment that declares nothing doesn't disagree
      Given the Swift file:
        """swift
        /// @lint.effect idempotant
        @Idempotent func save() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect     |
        | save        | idempotent |

    # They agree on the effect, and one says more. Should that one's key be kept?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/79
    @undecided
    Scenario: A key that only one of them names is a disagreement
      Given the Swift file:
        """swift
        /// @lint.effect externally_idempotent
        @ExternallyIdempotent(by: "token") func charge(token: String) {}
        /// @lint.effect externally_idempotent(by: token)
        @ExternallyIdempotent func refund(token: String) {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect |
        | charge      | none   |
        | refund      | none   |

    Scenario: The same key, in quotes in both
      Given the Swift file:
        """swift
        /// @lint.effect externally_idempotent(by: "token")
        @ExternallyIdempotent(by: "token") func charge(token: String) {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect                          |
        | charge      | externallyIdempotent(by: token) |

  Rule: A project can use attribute names of its own

    Scenario: They replace SwiftIdempotency's, except @Pure, which stays unless another name is given for it
      The names are for attributes only, so doc comments are read as before.

      Given the attributes that declare an effect are:
        | attribute | effect               |
        | Retryable | idempotent           |
        | Upsert    | idempotent           |
        | Keyed     | externallyIdempotent |
      And the Swift file:
        """swift
        @Retryable func save() {}
        @Upsert func update() {}
        @Keyed(by: "token") func charge(token: String) {}
        @Idempotent func theirs() {}
        @Pure func total() {}
        /// @lint.effect observational
        func log() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect                          |
        | save        | idempotent                      |
        | update      | idempotent                      |
        | charge      | externallyIdempotent(by: token) |
        | theirs      | none                            |
        | total       | pure                            |
        | log         | observational                   |

    Scenario: With another name for pure
      Given the attributes that declare an effect are:
        | attribute   | effect        |
        | Referential | pure          |
        | Once        | nonIdempotent |
        | Watching    | observational |
      And the Swift file:
        """swift
        @Referential func total() {}
        @Pure func theirs() {}
        @Once func send() {}
        @Watching func log() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect        |
        | total       | pure          |
        | theirs      | none          |
        | send        | nonIdempotent |
        | log         | observational |
