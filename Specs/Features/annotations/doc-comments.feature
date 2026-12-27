Feature: Declaring an effect in a doc comment
  An author can say what effect a function has, instead of leaving it to be worked out from its code. One way is a line
  in its doc comment, /// @lint.effect and a word. It needs no package, so it works in any project. The other is an
  attribute, which attributes.feature is about.

  EffectAnnotationParser reads what the author wrote. It doesn't check it against the code. lattice.feature says what
  the effects mean.

  Rule: The word after @lint.effect is the effect

    Scenario: Each word, and the effect it declares
      transactional_idempotent is for code that is safe to repeat only because a transaction holds it together. That
      isn't checked here, so it is taken as the least safe effect.

      Given the Swift file:
        """swift
        /// @lint.effect pure
        func total() {}
        /// @lint.effect observational
        func log() {}
        /// @lint.effect idempotent
        func save() {}
        /// @lint.effect externally_idempotent
        func charge() {}
        /// @lint.effect non_idempotent
        func send() {}
        /// @lint.effect transactional_idempotent
        func transfer() {}
        func plain() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect               |
        | total       | pure                 |
        | log         | observational        |
        | save        | idempotent           |
        | charge      | externallyIdempotent |
        | send        | nonIdempotent        |
        | transfer    | nonIdempotent        |
        | plain       | none                 |

    Scenario: The claim is taken as it is, whatever the code does
      Given the Swift file:
        """swift
        /// @lint.effect pure
        func roll() -> Int { print("rolling"); return Int.random(in: 1...6) }
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect |
        | roll        | pure   |

    Scenario: Any other word declares nothing, and so does the right word with something stuck to it
      Nothing says that the line wasn't understood. A space, a colon or an opening bracket ends the word, so a reason
      can follow it.

      Given the Swift file:
        """swift
        /// @lint.effect idempotant
        func misspelled() {}
        /// @lint.effect Idempotent
        func capital() {}
        /// @lint.effect idempotent, as it only sets a flag
        func comma() {}
        /// @lint.effect idempotent.
        func fullStop() {}
        /// @lint.effect
        /// idempotent
        func nextLine() {}
        /// @lint.effect idempotent as it only sets a flag
        func space() {}
        /// @lint.effect idempotent: it only sets a flag
        func colon() {}
        /// @lint.effect idempotent (it only sets a flag)
        func bracket() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect     |
        | misspelled  | none       |
        | capital     | none       |
        | comma       | none       |
        | fullStop    | none       |
        | nextLine    | none       |
        | space       | idempotent |
        | colon       | idempotent |
        | bracket     | idempotent |

    Scenario: It can come after other text on its line, and after lines that declare nothing
      Given the Swift file:
        """swift
        /// Saves the note. @lint.effect idempotent
        func save() {}
        /// Saves the note.
        /// @lint.effect idempotant
        /// @lint.effect idempotent
        func saveAgain() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect     |
        | save        | idempotent |
        | saveAgain   | idempotent |

    # Should two that disagree declare nothing, as an attribute and a comment that disagree do?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/79
    @undecided
    Scenario: Of two lines that disagree, the first is read
      Given the Swift file:
        """swift
        /// @lint.effect idempotent
        /// @lint.effect non_idempotent
        func save() {}
        /// @lint.effect non_idempotent
        /// @lint.effect idempotent
        func send() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect        |
        | save        | idempotent    |
        | send        | nonIdempotent |

  Rule: An externally idempotent function can name the parameter that takes the key

    Scenario: With by: and the parameter's name
      Without by: there is no name, and the effect is declared all the same.

      Given the Swift file:
        """swift
        /// @lint.effect externally_idempotent(by: token)
        func charge(token: String) {}
        /// @lint.effect externally_idempotent ( by:token )
        func spaced(token: String) {}
        /// @lint.effect externally_idempotent(token)
        func unlabelled(token: String) {}
        /// @lint.effect idempotent(by: token)
        func save(token: String) {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect                          |
        | charge      | externallyIdempotent(by: token) |
        | spaced      | externallyIdempotent(by: token) |
        | unlabelled  | externallyIdempotent            |
        | save        | idempotent                      |

    # SwiftIdempotency's docs write it like this: https://github.com/Joseph-Cursio/SwiftEffectInference/issues/77
    @wip
    Scenario: With the name in quotes, as the attribute has it
      Given the Swift file:
        """swift
        /// @lint.effect externally_idempotent(by: "token")
        func charge(token: String) {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect                          |
        | charge      | externallyIdempotent(by: token) |

  Rule: The line can be in any doc comment before the func, let or var

    Scenario: Above the declaration, or among its attributes and modifiers
      Given the Swift file:
        """swift
        /// @lint.effect pure

        func blankLineBetween() {}
        /// @lint.effect pure
        @MainActor public func above() {}
        @MainActor
        /// @lint.effect pure
        public func afterAnAttribute() {}
        @MainActor
        /// @lint.effect pure
        @discardableResult func betweenAttributes() -> Int { 1 }
        struct Store {
            public
            /// @lint.effect pure
            static func afterAModifier() {}
            static
            /// @lint.effect pure
            func beforeFunc() {}
        }
        """
      When the annotations are read
      Then the annotations say:
        | declaration       | effect |
        | blankLineBetween  | pure   |
        | above             | pure   |
        | afterAnAttribute  | pure   |
        | betweenAttributes | pure   |
        | afterAModifier    | pure   |
        | beforeFunc        | pure   |

    Scenario: Not after the func, in the body, at the end of the line before, or on the type around it
      Given the Swift file:
        """swift
        func /// @lint.effect pure
            afterFunc() {}
        func inTheBody() {
            /// @lint.effect pure
        }
        let size = 1 /// @lint.effect pure
        func lineBefore() {}
        /// @lint.effect pure
        struct Store { func inAType() {} }
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect |
        | afterFunc   | none   |
        | inTheBody   | none   |
        | size        | none   |
        | lineBefore  | none   |
        | inAType     | none   |

    Scenario: A block doc comment works too, and an ordinary comment doesn't
      Given the Swift file:
        """swift
        /** @lint.effect pure */
        func block() {}
        /**
         * Adds up the prices.
         * @lint.effect pure
         */
        func longBlock() {}
        // @lint.effect pure
        func ordinary() {}
        /* @lint.effect pure */
        func ordinaryBlock() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration   | effect |
        | block         | pure   |
        | longBlock     | pure   |
        | ordinary      | none   |
        | ordinaryBlock | none   |

    # A block is read as one line, up to its closing */:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/45
    @wip
    Scenario Outline: In a block, <case>
      Given the Swift file:
        """swift
        /**
         * <first>
         * <second>*/
        func total() {}
        """
      When the annotations are read
      Then the annotations say:
        | declaration | effect |
        | total       | pure   |

      Examples:
        | case                                        | first               | second              |
        | the word can end at the closing mark        | Adds up the prices. | @lint.effect pure   |
        | a line that declares nothing is passed over | @lint.effect pur    | @lint.effect pure . |
