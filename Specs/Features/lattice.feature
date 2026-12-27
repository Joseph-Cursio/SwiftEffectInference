Feature: The effects, and how they combine
  An Effect says how safe a function is to run again, which is what a caller needs to know before retrying it after a
  failure. There are five, in one order from the safest to the least safe:

  - pure: nothing but a result worked out from the arguments. It is the only one that also says the result is always the
    same.
  - observational: it may read outside state or write a log, and nothing the program does depends on how often it runs.
  - idempotent: running it twice leaves things as running it once does.
  - externallyIdempotent: idempotent only if the caller passes a key that lets the other side drop repeats, as payment
    services do. It can name the parameter that takes the key, written here as externallyIdempotent(by: token).
  - nonIdempotent: running it twice isn't the same as running it once.

  A function that calls others is as safe as the least safe of them, so effects combine to the less safe one. Papers
  call this the least upper bound, and the code lub.

  SwiftIdempotency has two more, transactional_idempotent and unknown. Neither has a place in a single order, so Effect
  leaves them out.

  Rule: There are five effects, in one order

    Scenario: From the safest to run again to the least safe
      A rank is only for comparing two effects. The numbers can change when an effect is added, as they did for pure.

      Then the effects, the safest first, are:
        | effect               | rank |
        | pure                 | 0    |
        | observational        | 1    |
        | idempotent           | 2    |
        | externallyIdempotent | 3    |
        | nonIdempotent        | 4    |

  Rule: Two effects combine to the less safe one

    Scenario: Every pair
      The table reads the same across as down, so which effect comes first doesn't matter.

      Then combining two effects gives:
        | combined with        | pure                 | observational        | idempotent           | externallyIdempotent | nonIdempotent |
        | pure                 | pure                 | observational        | idempotent           | externallyIdempotent | nonIdempotent |
        | observational        | observational        | observational        | idempotent           | externallyIdempotent | nonIdempotent |
        | idempotent           | idempotent           | idempotent           | idempotent           | externallyIdempotent | nonIdempotent |
        | externallyIdempotent | externallyIdempotent | externallyIdempotent | externallyIdempotent | externallyIdempotent | nonIdempotent |
        | nonIdempotent        | nonIdempotent        | nonIdempotent        | nonIdempotent        | nonIdempotent        | nonIdempotent |

  Rule: A list of effects combines to the least safe one in it

    Scenario: Whatever its length and order
      Then combining lists of effects gives:
        | effects                                            | combined      |
        | idempotent                                         | idempotent    |
        | pure, pure, pure                                   | pure          |
        | pure, observational, idempotent                    | idempotent    |
        | nonIdempotent, pure, idempotent                    | nonIdempotent |
        | observational, nonIdempotent, externallyIdempotent | nonIdempotent |

    Scenario: An empty list has no effect at all, rather than pure
      A function that calls nothing known hasn't been shown to be safe.

      Then combining lists of effects gives:
        | effects | combined |
        |         | none     |

  Rule: The parameter that takes the key stays with its effect

    Scenario: It is kept beside safer effects, and lost with its effect to a less safe one
      Then combining lists of effects gives:
        | effects                                        | combined                        |
        | externallyIdempotent(by: token), idempotent    | externallyIdempotent(by: token) |
        | pure, externallyIdempotent(by: token)          | externallyIdempotent(by: token) |
        | externallyIdempotent(by: token), nonIdempotent | nonIdempotent                   |

    Scenario: Of several, the first one's is kept
      This is the only case where the order matters. An effect that names no parameter counts as well: when it comes
      first, the result names none.

      Then combining lists of effects gives:
        | effects                                                                    | combined                            |
        | externallyIdempotent(by: token), externallyIdempotent(by: requestID)       | externallyIdempotent(by: token)     |
        | externallyIdempotent(by: requestID), externallyIdempotent(by: token)       | externallyIdempotent(by: requestID) |
        | pure, externallyIdempotent(by: token), externallyIdempotent(by: requestID) | externallyIdempotent(by: token)     |
        | externallyIdempotent, externallyIdempotent(by: token)                      | externallyIdempotent                |
        | externallyIdempotent(by: token), externallyIdempotent                      | externallyIdempotent(by: token)     |
