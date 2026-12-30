Feature: Judging the functions of a whole package
  A tool looks at a package, not at one file, and a function in one file often makes a value of a type from another.
  ConstructionFacts holds what making each of the package's types runs, such as a default value that makes a new
  identifier. A tool builds it once, from all of the package's own files, and gives it to the PurityInferrer that judges
  every function.

  construction.feature has the rules for what counts as making a type, each with one file. This one is about what
  changes when there are more.

  Rule: What is written in a type's initializers and stored properties counts, whichever file of the package it is in

    What a function called there does isn't followed, as the last rule says.

    Scenario: An identifier or date made by a type, an added initializer or a superclass in another file refutes
      Given the Swift file:
        """swift
        func order(_ dish: String) -> Order { Order(dish: dish) }
        func repeated(_ order: Order) -> Order { Order(again: order) }
        func copied(_ id: UUID, _ dish: String) -> Order { Order(id: id, dish: dish) }
        func takeaway() -> Takeaway { Takeaway() }
        func table(_ seats: Int) -> Table { Table(seats: seats) }
        """
      And another Swift file:
        """swift
        struct Order { var id = UUID(); var dish: String }
        final class Takeaway: Delivery {}
        struct Table { let seats: Int }
        """
      And another Swift file:
        """swift
        extension Order { init(again order: Order) { self.init(id: UUID(), dish: order.dish) } }
        class Delivery { let requested = Date() }
        """
      When construction facts are built from every file
      And the purity of every function in every file is inferred
      Then the verdicts are:
        | function | verdict |
        | order    | refuted |
        | repeated | refuted |
        | copied   | pure    |
        | takeaway | refuted |
        | table    | pure    |

    Scenario: A new identifier refutes from two files away, and behind another name for the type
      Given the Swift file:
        """swift
        func basket() -> Basket { Basket() }
        func bag() -> Bag { Bag() }
        """
      And another Swift file:
        """swift
        struct Basket { let receipt = Receipt() }
        typealias Bag = Basket
        """
      And another Swift file:
        """swift
        struct Receipt { let number = UUID() }
        """
      When construction facts are built from every file
      And the purity of every function in every file is inferred
      Then the verdicts are:
        | function | verdict |
        | basket   | refuted |
        | bag      | refuted |

    Scenario: A type of the same name in another file counts too
      Files don't say which module they belong to, so either Guest could be the one meant, and any doubt refutes. That
      is a reason to leave a package's tests out: a sample type in them can refute a function they don't touch.

      Given the Swift file:
        """swift
        struct Guest { let name: String }
        func guest(_ name: String) -> Guest { Guest(name: name) }
        """
      And another Swift file:
        """swift
        struct Guest { let id = UUID(); let name: String }
        """
      When construction facts are built from every file
      And the purity of every function in every file is inferred
      Then the verdicts are:
        | function | verdict |
        | guest    | refuted |

    # A private type can only be meant in its own file, so guest can't build the one with an identifier.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/121
    @wip
    Scenario: A private type of the same name in another file doesn't count
      Given the Swift file:
        """swift
        struct Guest { let name: String }
        func guest(_ name: String) -> Guest { Guest(name: name) }
        """
      And another Swift file:
        """swift
        private struct Guest { let id = UUID(); let name: String }
        """
      When construction facts are built from every file
      And the purity of every function in every file is inferred
      Then the verdicts are:
        | function | verdict |
        | guest    | pure    |

  Rule: Beside a Date that only names a type, a simple property or function of any of the files is known

    A Date in a function's text refutes it if anything beside it is unknown, as that could be what reads the clock. The
    facts tell which names are the package's own. The types in their declarations have to be known as well.

    Scenario: A property and a function from another file, and a property that no file declares
      Given the Swift file:
        """swift
        func lastVisit(_ visits: [Visit]) -> Date? { let day: Date? = visits.last?.day; return day }
        func nights(_ stay: Stay) -> Int { let booked: [Date: Int] = [:]; return length(stay) + booked.count }
        func guests(_ party: Party) -> Int { let arrivals: [Date: Int] = [:]; return party.size + arrivals.count }
        """
      And another Swift file:
        """swift
        struct Visit { let day: Date }
        struct Stay { let nights: Int }
        func length(_ stay: Stay) -> Int { stay.nights }
        """
      When construction facts are built from every file
      And the purity of every function in every file is inferred
      Then the verdicts are:
        | function  | verdict | reason                                      |
        | lastVisit | pure    |                                             |
        | nights    | pure    |                                             |
        | guests    | refuted | references the nondeterminism marker `Date` |
        | length    | pure    |                                             |

  Rule: What a called function does isn't followed, in the same file or another

    Scenario: A function that calls one that prints is still judged pure
      The facts are only about making types. A tool that needs to know what a call does has to look up the called
      function's own verdict. A type that none of the files declares is as unknown as a function that none declares.

      Given the Swift file:
        """swift
        func total(_ prices: [Int]) -> Int { record(prices.count); return prices.reduce(0, +) }
        func ticket() -> Ticket { Ticket() }
        func invoice() -> Invoice { Invoice() }
        """
      And another Swift file:
        """swift
        func record(_ count: Int) { print(count) }
        struct Ticket { let number = nextNumber() }
        func nextNumber() -> Int { Int.random(in: 1...999) }
        """
      When construction facts are built from every file
      And the purity of every function in every file is inferred
      Then the verdicts are:
        | function   | verdict | reason                                        |
        | total      | pure    |                                               |
        | ticket     | pure    |                                               |
        | invoice    | pure    |                                               |
        | record     | refuted | references the side-effect marker `print`     |
        | nextNumber | refuted | references the nondeterminism marker `random` |
