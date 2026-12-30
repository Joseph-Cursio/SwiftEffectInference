Feature: Two answers about one function
  A tool can ask the library about a function in two ways. PurityInferrer reads the function's own text, and calls it
  pure if nothing there says otherwise. EffectSymbolTable looks at the calls in its body, and calls it pure only if
  every one of them is known to be. So one function can get two answers, and neither alone tells a tool that a function
  and everything it calls is pure.

  Rule: PurityInferrer doesn't see what a called function does

    Scenario: A function that sends mail, or calls one that prints, is still pure to PurityInferrer
      The calls in their bodies tell more: remind sends something, by the name of the call. No effect, as for total and
      log, means that nothing is known about them, not that they are safe.

      Given the Swift file:
        """swift
        func remind(_ customer: Customer) -> Bool { mailer.send(customer.address); return true }
        func total(_ prices: [Int]) -> Int { log(prices); return prices.count }
        func log(_ prices: [Int]) { print(prices) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                    |
        | remind   | pure    |                                           |
        | total    | pure    |                                           |
        | log      | refuted | references the side-effect marker `print` |
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on |
        | remind   | nonIdempotent | a guess  |
        | total    | none          |          |
        | log      | none          |          |

  Rule: Without an annotation, no body gives pure

    # Should a function that calls nothing, and that PurityInferrer calls pure, have the effect pure? Today none does,
    # so nothing can be built on it. In a project without annotations no answer says that a function and everything it
    # calls is pure, and a tool has to follow the calls itself.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/139
    @undecided
    Scenario: A function that only calculates has no effect, and neither has one that calls it
      Given the Swift file:
        """swift
        func double(_ price: Int) -> Int { price * 2 }
        func quadruple(_ price: Int) -> Int { double(double(price)) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict |
        | double    | pure    |
        | quadruple | pure    |
      When effects are followed from function to function
      Then the bodies give:
        | function  | effect |
        | double    | none   |
        | quadruple | none   |

    Scenario: Once its author declares it pure, its callers are known to be pure too
      A function that declares its effect gets none from its body, as the author has spoken.

      Given the Swift file:
        """swift
        @Pure func double(_ price: Int) -> Int { price * 2 }
        func quadruple(_ price: Int) -> Int { double(double(price)) }
        func octuple(_ price: Int) -> Int { double(quadruple(price)) }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function  | effect | depth | rests on     |
        | double    | none   |       |              |
        | quadruple | pure   | 1     | declarations |
        | octuple   | pure   | 2     | declarations |

  Rule: The effect pure rules out most changes to state, and the verdict pure doesn't

    One is missed: a change to a shared object through a var, as in var own = cart; own.total = double(price).

    # Should PurityInferrer refute sell, or the docs tell tools to look for such changes themselves? Today a tool that
    # asks only PurityInferrer may run sell thousands of times. changing-state.feature has more of these.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125
    @undecided
    Scenario: A function that adds to a total outside itself is pure only to PurityInferrer
      Both take a total of the function's own for harmless.

      Given the Swift file:
        """swift
        @Pure func double(_ price: Int) -> Int { price * 2 }
        var income = 0

        func sell(_ price: Int) { income += double(price) }
        func sum(_ prices: [Int]) -> Int {
            var total = 0
            for price in prices { total += double(price) }
            return total
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | double   | pure    |
        | sell     | pure    |
        | sum      | pure    |
      When effects are followed from function to function
      Then the bodies give:
        | function | effect |
        | double   | none   |
        | sell     | none   |
        | sum      | pure   |

  Rule: What an author declares counts for the callers, and PurityInferrer doesn't read it

    Scenario: A function declared pure that prints is refuted, and its caller is still pure
      So a tool can ask PurityInferrer about each function that is declared pure, to find a claim that isn't true.

      Given the Swift file:
        """swift
        @Pure func tax(_ price: Int) -> Int { print(price); return price / 5 }
        func withTax(_ price: Int) -> Int { price + tax(price) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                    |
        | tax      | refuted | references the side-effect marker `print` |
        | withTax  | pure    |                                           |
      When effects are followed from function to function
      Then the bodies give:
        | function | effect | rests on     |
        | tax      | none   |              |
        | withTax  | pure   | declarations |
