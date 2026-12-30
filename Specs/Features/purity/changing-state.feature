Feature: Functions that change something
  A function can change what was there before it ran: the value it is called on, a value it was handed, or a counter
  that the whole program shares. Running it twice can then differ from running it once, and a test that runs it leaves
  its changes behind.

  PurityInferrer doesn't look at such changes in a function, as the README says. So its "pure" means that it found no
  other reason against, and a tool that runs functions has to look for changes itself. functions.feature and
  accessors.feature state the limit in one scenario each. This feature shows what it means for everyday code.

  Rule: Changing a variable, wherever it is kept, isn't held against a function

    It is when the variable is reached by a name on the lists in markers.feature, such as UserDefaults.

    # Should a change to the function's own value, or to an inout one, count against it? The signature shows it, with
    # mutating or inout, and a tool can test such a function on a copy. But no doc tells a tool how to use the verdict
    # safely. BodyEffectInferrer does count a change to an inout value, as bodies/combining.feature shows. This is what
    # happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125
    @undecided
    Scenario: A function that changes its own value, or an inout one, is judged pure
      Given the Swift file:
        """swift
        struct Basket {
            var items: [String] = []
            mutating func add(_ item: String) { items.append(item) }
            mutating func takeLast() -> String? { items.popLast() }
            mutating func empty() { self = Basket() }
        }
        func serve(_ order: inout Order) { order.isServed = true }
        func next(in queue: inout [String]) -> String { queue.removeFirst() }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | add      | pure    |
        | takeLast | pure    |
        | empty    | pure    |
        | serve    | pure    |
        | next     | pure    |

    # Nothing in these signatures shows the change, and the first two give another answer on each call. Should they be
    # refuted, or should the docs give tools a way to leave them out? A tool that trusts the verdict proposes a "same
    # input, same output" test that fails, or changes what other tests see. This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125
    @undecided
    Scenario: A function that changes a shared counter or an object is judged pure
      Given the Swift file:
        """swift
        var served = 0
        func ticket() -> Int { served += 1; return served }
        enum Invoice {
            static var last = 0
            static func number() -> Int { last += 1; return last }
        }
        final class Shop {
            var isOpen = false
            var prices: [String: Int] = [:]
            func open() -> Bool { isOpen = true; return isOpen }
            func setPrice(_ price: Int, of item: String) -> Int { prices[item] = price; return prices.count }
        }
        func close(_ shop: Shop) -> Shop { shop.isOpen = false; return shop }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | ticket   | pure    |
        | number   | pure    |
        | open     | pure    |
        | setPrice | pure    |
        | close    | pure    |

    # A function that returns nothing is there to change something, or to call a function that does. In a sample of 160
    # functions judged pure in eight open-source projects, 59 returned nothing, and only 4 of those were pure. Should
    # the verdict say so, or the docs tell tools to leave such functions out? This is what happens today:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/125
    @undecided
    Scenario: A function that returns nothing is judged pure, whether or not it does anything
      Given the Swift file:
        """swift
        final class Alarm {
            var isRinging = false
            func stop() { isRinging = false }
            func snooze(_ minutes: Int) { ring(after: minutes) }
            func ignore() {}
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | stop     | pure    |
        | snooze   | pure    |
        | ignore   | pure    |

  Rule: A function that changes only its own variables is pure

    Scenario: A sorted copy of what it was given, and a counter that starts from 0 on each call
      Given the Swift file:
        """swift
        func cheapestFirst(_ prices: [Int]) -> [Int] { var sorted = prices; sorted.sort(); return sorted }
        func numbered(_ guests: [String]) -> [String] {
            var last = 0
            var lines: [String] = []
            for guest in guests { last += 1; lines.append("\(last) \(guest)") }
            return lines
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function      | verdict |
        | cheapestFirst | pure    |
        | numbered      | pure    |

  Rule: A closure that changes a variable from outside itself is refuted, though a function isn't

    Changing what it was handed, an inout value or an object, isn't held against a closure either.

    Scenario: A closure that changes the shared counter or the basket is refuted
      closures.feature and captured-writes.feature say which changes are seen in a closure.

      Given the Swift file:
        """swift
        let ticket = { () -> Int in served += 1; return served }
        let fill = { (items: [String]) in basket.append(contentsOf: items) }
        let sum = { (prices: [Int]) -> Int in var total = 0; for price in prices { total += price }; return total }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                          |
        | ticket  | refuted | writes to the captured `served` |
        | fill    | refuted | writes to the captured `basket` |
        | sum     | pure    |                                 |

  Rule: Known gap, where writing to a log is judged pure and shouldn't be

    A function that makes its logger itself, as in `let log = Logger()`, is refuted, as markers.feature shows. With
    `let log: Logger = .init()` it isn't.

    # A logger is mostly made once and kept, and today a function that writes to it is judged pure. A tool that runs it
    # many times fills the log. CallSiteEffectInferrer does see that each of these calls writes to a log.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/123
    @wip
    Scenario Outline: Writing to a logger kept in <place> is a side effect
      Given the Swift file:
        """swift
        let shopLogger = Logger(label: "shop")
        struct Till {
            static let sharedLogger = Logger(label: "tills")
            let logger = Logger(label: "till")
            func total(_ prices: [Int]) -> Int { <logger>.info("adding up"); return prices.reduce(0, +) }
        }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | total    | refuted |

      Examples:
        | place                | logger            |
        | a property           | logger            |
        | a static property    | Till.sharedLogger |
        | a top-level constant | shopLogger        |
