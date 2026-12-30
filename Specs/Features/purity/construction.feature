Feature: Purity of a function that constructs a type
  Constructing a type runs code that the function doesn't show: the default values of stored properties, and the
  initializer. With let id = UUID() in a struct, a function that makes one gives a different answer each time, and its
  own text says nothing about it.

  ConstructionFacts holds what constructing each of a package's types runs. It is built once, from all of the package's
  sources, and given to PurityInferrer. In these scenarios one file stands for the whole package.

  It is about nondeterminism and side effects only. Where Swift's rules leave open which type or initializer is meant,
  every one it could be counts, so some functions are refuted that needn't be.

  Rule: A function that constructs a type is refuted for what the construction runs, once the facts are given

    Scenario: Without the facts, constructing a type isn't seen
      Given the Swift file:
        """swift
        struct Note { let id = UUID(); let title: String }
        func note(_ title: String) -> Note { Note(title: title) }
        """
      When the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason |
        | note     | pure    |        |

    Scenario: With them, the reason names the type and the property
      A function that takes the type or hands it back, or casts to it, constructs nothing.

      Given the Swift file:
        """swift
        struct Note { let id = UUID(); let title: String }
        func note(_ title: String) -> Note { Note(title: title) }
        func titles(_ notes: [Note]) -> [String] { notes.map(\.title) }
        func latest(_ notes: [Note]) -> Note? { notes.last }
        func only(_ values: [Any]) -> [Note] { values.compactMap { $0 as? Note } }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                           |
        | note     | refuted | constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |
        | titles   | pure    |                                                                                                                  |
        | latest   | pure    |                                                                                                                  |
        | only     | pure    |                                                                                                                  |

    Scenario: In a default value, and in a function that throws, which is then refuted outright
      Given the Swift file:
        """swift
        struct Note { let id = UUID() }
        func count(_ note: Note = Note()) -> Int { 1 }
        func parse(_ text: String) throws -> Note { Note() }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                                                       |
        | count    | refuted | the default value of `note` constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |
        | parse    | refuted | constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID`                             |

    Scenario: In a closure
      Given the Swift file:
        """swift
        struct Note { let id = UUID() }
        let notes = titles.map { _ in Note() }
        """
      When construction facts are built from the file
      And the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                                                                                           |
        | notes   | refuted | constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |

    Scenario: In a computed property
      Given the Swift file:
        """swift
        struct Note { let id = UUID() }
        var blank: Note { Note() }
        """
      When construction facts are built from the file
      And the purity of every property with accessors is inferred
      Then the verdicts are:
        | property | verdict | reason                                                                                                           |
        | blank    | refuted | constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |

    Scenario: A marker in the function's own text comes first, and a trap after
      Given the Swift file:
        """swift
        struct Note { let id = UUID() }
        func logged() -> Note { let note = Note(); print(note); return note }
        func unwrapped(_ text: String?) -> Note { use(text!); return Note() }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict | reason                                                                                                           |
        | logged    | refuted | references the side-effect marker `print`                                                                        |
        | unwrapped | refuted | constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |

  Rule: Construction runs stored defaults, the initializer, and the same for a superclass and for types inside it

    Scenario: Each type that can refute, and what in it does
      A type is here if any way of constructing it refutes. Only one of Item's initializers makes an identifier. Page
      runs nothing that refutes, so it isn't here.

      Given the Swift file:
        """swift
        struct Stamp { let made = Date() }
        final class Session { var log = FileManager.default }
        struct Item {
            let id: UUID
            init(id: UUID) { self.id = id }
            init(name: String) { id = UUID() }
        }
        struct Order { let at: Date; init(at: Date = Date()) { self.at = at } }
        class Base { let id = UUID() }
        final class Derived: Base { }
        struct Report { let stamp = Stamp(); let pages: Int }
        enum Shop { struct Cart { let id = UUID() } }
        struct Page { var size = 20; let title: String }
        """
      When construction facts are built from the file
      Then constructing these types is refuted:
        | type      | reason                                                                                                                                                                                        |
        | Base      | constructs `Base`, and the default value of its stored property `id` references the nondeterminism marker `UUID`                                                                              |
        | Derived   | constructs `Derived`, a subclass of `Base`, which constructs `Base`, and the default value of its stored property `id` references the nondeterminism marker `UUID`                            |
        | Item      | constructs `Item` through `init(name:)`, whose body references the nondeterminism marker `UUID`                                                                                               |
        | Order     | constructs `Order` through `init(at:)` without `at`, whose default references the nondeterminism marker `Date`                                                                                |
        | Report    | constructs `Report`, and the default value of its stored property `stamp` constructs `Stamp`, and the default value of its stored property `made` references the nondeterminism marker `Date` |
        | Session   | constructs `Session`, and the default value of its stored property `log` references the side-effect marker `FileManager`                                                                      |
        | Shop.Cart | constructs `Shop.Cart`, and the default value of its stored property `id` references the nondeterminism marker `UUID`                                                                         |
        | Stamp     | constructs `Stamp`, and the default value of its stored property `made` references the nondeterminism marker `Date`                                                                           |

    Scenario: A default that leaves its type to the property is read with that type
      Given the Swift file:
        """swift
        struct Visit { var at: Date = .now; let page: String }
        struct Ticket { let ids: [UUID] = [.init()] }
        struct Style { var locale: Locale = .current }
        """
      When construction facts are built from the file
      Then constructing these types is refuted:
        | type   | reason                                                                                                                    |
        | Style  | constructs `Style`, and the default value of its stored property `locale` reads the ambient environment: `Locale.current` |
        | Ticket | constructs `Ticket`, and the default value of its stored property `ids` references the nondeterminism marker `UUID`       |
        | Visit  | constructs `Visit`, and the default value of its stored property `at` references the nondeterminism marker `.now`         |

    Scenario: A property wrapper is constructed with the type that uses it
      Given the Swift file:
        """swift
        @propertyWrapper struct Logged {
            var wrappedValue: Int
            init(wrappedValue: Int) { print("set"); self.wrappedValue = wrappedValue }
        }
        struct Counter { @Logged var count = 0 }
        """
      When construction facts are built from the file
      Then constructing these types is refuted:
        | type    | reason                                                                                                                                                                             |
        | Counter | constructs `Counter`, and the default value of its stored property `count` constructs `Logged` through `init(wrappedValue:)`, whose body references the side-effect marker `print` |
        | Logged  | constructs `Logged` through `init(wrappedValue:)`, whose body references the side-effect marker `print`                                                                            |

    Scenario: What doesn't run on construction
      A static default runs once, a lazy one when it is first read, a getter or an observer later, and a @StateObject's
      value when the view appears.

      Given the Swift file:
        """swift
        struct Clock {
            static let start = Date()
            lazy var first = Date()
            var now: Date { Date() }
            var ticks = 0 { didSet { print(ticks) } }
            @StateObject var model = Model(id: UUID())
        }
        func clock() -> Clock { Clock() }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | clock    | pure    |

    Scenario: A trap, and what a called function does, aren't followed, as in any function
      Given the Swift file:
        """swift
        struct Percent { let value: Int; init(_ value: Int) { precondition(value >= 0); self.value = value } }
        struct Note { let id = makeID() }
        func makeID() -> UUID { UUID() }
        func half() -> Percent { Percent(50) }
        func note() -> Note { Note() }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                      |
        | makeID   | refuted | references the nondeterminism marker `UUID` |
        | half     | pure    |                                             |
        | note     | pure    |                                             |

  Rule: Only what the call reaches counts, so passing the value in stays pure

    Scenario: A default that the call replaces doesn't run
      A let with a default can't be replaced. Passed as a function, Draft's initializer takes the identifier as an
      argument, and Label's can't, so it makes one.

      Given the Swift file:
        """swift
        struct Draft { var id = UUID(); var title: String }
        struct Order { let at: Date; init(at: Date = Date()) { self.at = at } }
        struct Label { let id = UUID(); let text: String }
        func draft(_ title: String) -> Draft { Draft(title: title) }
        func draftWith(_ id: UUID, _ title: String) -> Draft { Draft(id: id, title: title) }
        func order() -> Order { Order() }
        func orderAt(_ date: Date) -> Order { Order(at: date) }
        func drafts(_ parts: [(UUID, String)]) -> [Draft] { parts.map(Draft.init) }
        func labels(_ texts: [String]) -> [Label] { texts.map(Label.init) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict | reason                                                                                                            |
        | draft     | refuted | constructs `Draft`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |
        | draftWith | pure    |                                                                                                                   |
        | order     | refuted | constructs `Order` through `init(at:)` without `at`, whose default references the nondeterminism marker `Date`    |
        | orderAt   | pure    |                                                                                                                   |
        | drafts    | pure    |                                                                                                                   |
        | labels    | refuted | constructs `Label`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |

    Scenario: The initializer is the one whose labels fit, followed through self.init and super.init
      Given the Swift file:
        """swift
        struct Item {
            let id: UUID
            init(id: UUID) { self.id = id }
            init(name: String) { self.init(id: UUID()) }
            init(text: String) { self.init(name: text) }
        }
        class Base {
            let id: UUID
            init() { id = UUID() }
            init(id: UUID) { self.id = id }
        }
        final class Child: Base {
            init(name: String) { super.init() }
            init(name: String, id: UUID) { super.init(id: id) }
        }
        func named(_ name: String) -> Item { Item(name: name) }
        func textual(_ text: String) -> Item { Item(text: text) }
        func given(_ id: UUID) -> Item { Item(id: id) }
        func child(_ name: String) -> Child { Child(name: name) }
        func childWith(_ name: String, _ id: UUID) -> Child { Child(name: name, id: id) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function  | verdict | reason                                                                                                                                              |
        | named     | refuted | constructs `Item` through `init(name:)`, whose body references the nondeterminism marker `UUID`                                                     |
        | textual   | refuted | constructs `Item` through `init(text:)`, whose body constructs `Item` through `init(name:)`, whose body references the nondeterminism marker `UUID` |
        | given     | pure    |                                                                                                                                                     |
        | child     | refuted | constructs `Child` through `init(name:)`, whose body constructs `Base` through `init()`, whose body references the nondeterminism marker `UUID`     |
        | childWith | pure    |                                                                                                                                                     |

    Scenario: A call that no initializer fits counts if any way of constructing the type does
      A macro could have added the initializer, and what that runs can't be seen.

      Given the Swift file:
        """swift
        struct Event { var at: Date; init(now: Date = Date()) { at = now } }
        func event() -> Event { Event(at: .distantPast) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                           |
        | event    | refuted | constructs `Event` through `init(now:)` without `now`, whose default references the nondeterminism marker `Date` |

  Rule: A construction counts however it is written

    Scenario Outline: <form>
      Given the Swift file:
        """swift
        struct Note { let id = UUID(); var title = "" }
        typealias Memo = Note
        <function>
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                           |
        | f        | refuted | constructs `Note`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |

      Examples: The type is named
        | form                 | function                                                                               |
        | With .init           | func f() -> Note { Note.init(title: "x") }                                             |
        | With .self.init      | func f() -> Note { Note.self.init(title: "x") }                                        |
        | Behind a module      | func f() -> Note { Notes.Note(title: "x") }                                            |
        | Through a typealias  | func f() -> Note { Memo(title: "x") }                                                  |
        | Passed as a function | func f(_ titles: [String]) -> [Note] { titles.map(Note.init) }                         |
        | Decoded              | func f(_ data: Data) -> Note? { try? JSONDecoder().decode(Note.self, from: data) }     |
        | Decoded in an array  | func f(_ data: Data) -> [Note]? { try? JSONDecoder().decode([Note].self, from: data) } |

      Examples: The type comes from around it
        | form                            | function                                                              |
        | .init as the result             | func f() -> Note { .init() }                                          |
        | .init in an array               | func f() -> [Note] { [.init()] }                                      |
        | .init for an annotated constant | func f() -> Int { let note: Note = .init(); return note.title.count } |
        | .init after ??                  | func f(_ note: Note?) -> Note { note ?? .init() }                     |

      Examples: Nothing says the type, but Note's initializer has the label
        | form                 | function                                                                 |
        | .init in an argument | func f() -> Int { count(.init(title: "x")) }                             |
        | .init in a closure   | func f(_ titles: [String]) -> [Note] { titles.map { .init(title: $0) } } |

    Scenario: Self in a protocol extension is every type that conforms
      Given the Swift file:
        """swift
        protocol Resettable { init() }
        extension Resettable { func reset() -> Self { Self() } }
        struct Form: Resettable { let id = UUID() }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                           |
        | reset    | refuted | constructs `Form`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |

  Rule: Where a name could mean more than one type, any of them counts

    Scenario: A nested type is the one meant inside its own type, but not for certain in an extension of it
      Swift takes Store's own Parcel in the extension too. A type nested in an unrelated one is never meant.

      Given the Swift file:
        """swift
        enum Depot {
            struct Parcel { let id = UUID(); let title: String }
            struct Store {
                struct Parcel { let title: String }
                func inside(_ title: String) -> Parcel { Parcel(title: title) }
            }
        }
        extension Depot.Store { func extended(_ title: String) -> Parcel { Parcel(title: title) } }
        struct Letter { let title: String }
        enum Archive { struct Letter { let id = UUID(); let title: String } }
        func letter(_ title: String) -> Letter { Letter(title: title) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                                   |
        | inside   | pure    |                                                                                                                          |
        | extended | refuted | constructs `Depot.Parcel`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |
        | letter   | pure    |                                                                                                                          |

    # Swift takes Shop's own Item, and with the first struct in another file the function is judged pure:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/74
    @wip
    Scenario: A nested type is the one meant, with a top-level type of its name in the same file
      Given the Swift file:
        """swift
        struct Item { let id = UUID(); let title: String }
        struct Shop {
            struct Item { let title: String }
            func inside(_ title: String) -> Item { Item(title: title) }
        }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | inside   | pure    |

    Scenario: Another module's type with the name, or a .init with the same labels, is taken for the package's
      These two construct SwiftUI's Section and a CGPoint, so they are refuted for nothing. A .init whose labels no
      type of the package has isn't.

      Given the Swift file:
        """swift
        struct Section { let id = UUID(); var title: String }
        struct Point { let id = UUID(); let x: Double; let y: Double }
        func header(_ title: String) -> some View { SwiftUI.Section(title: title) }
        func move(_ path: Path) -> Path { path.moved(to: .init(x: 1, y: 2)) }
        func paint(_ color: Color) -> Paint { mix(.init(color: color)) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                                                                                              |
        | header   | refuted | constructs `Section`, and the default value of its stored property `id` references the nondeterminism marker `UUID` |
        | move     | refuted | constructs `Point`, and the default value of its stored property `id` references the nondeterminism marker `UUID`   |
        | paint    | pure    |                                                                                                                     |

    Scenario: A class that inherits from nothing, or has its own init, doesn't count for a .init with other labels
      A convenience init isn't enough, as the next scenario's comment says. Nor does a struct count, whatever it conforms
      to. Each of these three would refute a function that makes one.

      Given the Swift file:
        """swift
        final class Player: NSObject { let started = Date(); init(song: String) { super.init() } }
        final class Recorder { let started = Date() }
        struct Recording: Sendable { let started = Date() }
        func trashButton() -> Button { Button(icon: .init(systemName: "trash")) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict |
        | trashButton | pure    |

    # Today both functions are refuted, and the reason says that they construct AppDelegate, which they never mention.
    # A class or actor that has a protocol, or a superclass from outside the package, and no initializer of its own
    # besides convenience ones, is thought to take any labels. That matters when a default value in it refutes, such as
    # Date(). Of eight open-source projects, two had an AppDelegate like that. In one of them, the game isowords, it
    # refuted 42 functions, and the reason sends whoever reads it to the wrong file.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/116
    @wip
    Scenario Outline: A .init with labels AppDelegate doesn't declare doesn't make one, though it has <what it inherits>
      Given the Swift file:
        """swift
        <class>
        struct Point { let x: Int; let y: Int }
        func trashButton() -> Button { Button(icon: .init(systemName: "trash")) }
        func isAtOrigin(_ point: Point) -> Bool { point == .init(x: 0, y: 0) }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function    | verdict |
        | trashButton | pure    |
        | isAtOrigin  | pure    |

      Examples:
        | what it inherits            | class                                                                                |
        | a superclass                | final class AppDelegate: NSObject { let started = Date() }                           |
        | only a protocol             | final class AppDelegate: Sendable { let started = Date() }                           |
        | a protocol, in an extension | final class AppDelegate { let started = Date() }; extension AppDelegate: Sendable {} |

  Rule: The facts also tell the package's own names, so a Date that only names a type is let through in more places

    Without them, a Date counts anywhere inside a type, and beside any name the function doesn't declare itself, as
    markers.feature shows.

    Scenario: Inside a type of the package, and beside its members
      Given the Swift file:
        """swift
        struct Meeting { let day: Date }
        struct Diary {
            let meetings: [Meeting]
            func count() -> Int { let days: [Date: Int] = [:]; return days.count + meetings.count }
            func first(_ meeting: Meeting) -> Date { let day: Date = meeting.day; return day }
            func now() -> Date { Date() }
        }
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict | reason                                      |
        | count    | pure    |                                             |
        | first    | pure    |                                             |
        | now      | refuted | references the nondeterminism marker `Date` |

  Rule: Known gaps, where constructing a type isn't seen

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/68
    @wip
    Scenario Outline: Not seen: <construction>
      Given the Swift file:
        """swift
        <type>
        <function>
        """
      When construction facts are built from the file
      And the purity of every function is inferred
      Then the verdicts are:
        | function | verdict |
        | f        | refuted |

      Examples:
        | construction                         | type                                                                                             | function                                         |
        | an enum case's default               | enum Event { case opened(at: Date = Date()) }                                                    | func f() -> Event { .opened() }                  |
        | a literal                            | struct Tag: ExpressibleByStringLiteral { let id = UUID(); init(stringLiteral text: String) { } } | func f() -> Tag { "x" }                          |
        | a generic parameter                  | struct Tag: Makeable { let id = UUID() }                                                         | func f<T: Makeable>(_ type: T.Type) -> T { T() } |
        | .init() with nothing to say its type | struct Tag { let id = UUID() }                                                                   | func f() -> Int { count(.init()) }               |
        | a wrapper from another module        | struct Screen { @AppStorage("launches") var launches = 0 }                                       | func f() -> Screen { Screen() }                  |
        | a deinit                             | final class File { deinit { print("closed") } }                                                  | func f() -> Int { _ = File(); return 1 }         |
