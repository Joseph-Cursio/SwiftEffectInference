Feature: Reading another tool's markers from doc comments
  A tool can have markers of its own in doc comments, as SwiftProjectLint has @lint.context for how a handler is run.
  EffectAnnotationParser offers the parts it reads @lint.effect with, so that a tool needn't write them again: which
  comments belong to a declaration, their lines, and the word after a marker. What the word means is the tool's to say.

  Rule: The marker can be in any doc comment before the func, let or var

    Scenario: Above the declaration, or among its attributes and modifiers
      Swift's parser gives a comment to whatever comes right after it, which is often an attribute.

      Given the Swift file:
        """swift
        /// @lint.context once
        func above() {}
        /// @lint.context once
        @MainActor public func aboveAnAttribute() {}
        @MainActor
        /// @lint.context once
        public func afterAnAttribute() {}
        struct Handlers {
            public
            /// @lint.context once
            static let afterAModifier = { charge() }
        }
        func none() {}
        """
      When the doc comments are read
      Then the first word after "@lint.context" is:
        | declaration      | word |
        | above            | once |
        | aboveAnAttribute | once |
        | afterAnAttribute | once |
        | afterAModifier   | once |
        | none             |      |

    Scenario: In a block too, but not in an ordinary comment
      Given the Swift file:
        """swift
        /** @lint.context once */
        func block() {}
        /**
         * Charges the card.
         * @lint.context once
         */
        func longBlock() {}
        // @lint.context once
        func ordinary() {}
        /* @lint.context once */
        func ordinaryBlock() {}
        """
      When the doc comments are read
      Then the first word after "@lint.context" is:
        | declaration   | word |
        | block         | once |
        | longBlock     | once |
        | ordinary      |      |
        | ordinaryBlock |      |

    Scenario: Not after the func, in the body, or on the type around it
      Given the Swift file:
        """swift
        func /// @lint.context once
            afterFunc() {}
        func inTheBody() {
            /// @lint.context once
        }
        /// @lint.context once
        struct Handlers { func inAType() {} }
        """
      When the doc comments are read
      Then the first word after "@lint.context" is:
        | declaration | word |
        | afterFunc   |      |
        | inTheBody   |      |
        | inAType     |      |

  Rule: The word after a marker ends at a space, a bracket or a colon

    Scenario: What comes after the word is left out, and what comes before the marker is passed over
      Then the word after "@lint.context" in each line is:
        | line                                 | word              |
        | @lint.context strict_replayable      | strict_replayable |
        | @lint.context once, then forget      | once,             |
        | @lint.context once (see the docs)    | once              |
        | @lint.context once(by: key)          | once              |
        | @lint.context once: it charges       | once              |
        | Charges the card. @lint.context once | once              |

    Scenario: No word
      Then the word after "@lint.context" in each line is:
        | line                 | word |
        | @lint.context        |      |
        | @lint.context: once  |      |
        | @lint.context (once) |      |
        | @LINT.CONTEXT once   |      |
        | @lint.effect pure    |      |

    # Should there have to be a space after the marker?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/110
    @undecided
    Scenario: The marker can be the start of a longer word
      Then the word after "@lint.context" in each line is:
        | line                | word |
        | @lint.contexts once | s    |
        | @lint.contextonce   | once |

  Rule: A tool can read the lines itself

    # Each line keeps its ///, and those above the declaration are given twice:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/45
    @wip
    Scenario: Each line once, without its ///
      Given the Swift file:
        """swift
        /// Charges the card.
        /// @lint.context once
        func charge() {}
        /// @lint.context replayable
        @MainActor
        /// Shows the receipt.
        func show() {}
        """
      When the doc comments are read
      Then the doc comments have these lines:
        | declaration | line                     |
        | charge      | Charges the card.        |
        | charge      | @lint.context once       |
        | show        | @lint.context replayable |
        | show        | Shows the receipt.       |

    # A block is given as one line, with its marks:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/45
    @wip
    Scenario: Each line of a block
      Given the Swift file:
        """swift
        /**
         * Charges the card.
         * @lint.context once
         */
        func charge() {}
        """
      When the doc comments are read
      Then the doc comments have these lines:
        | declaration | line               |
        | charge      | Charges the card.  |
        | charge      | @lint.context once |

    # The closing mark is read as part of the word:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/45
    @wip
    Scenario: The last word of a block can stand right before its closing mark
      Given the Swift file:
        """swift
        /** @lint.context once*/
        func charge() {}
        """
      When the doc comments are read
      Then the first word after "@lint.context" is:
        | declaration | word |
        | charge      | once |
