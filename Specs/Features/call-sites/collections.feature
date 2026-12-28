Feature: Calls on the standard library's collections
  append is one of the names that names.feature takes for nonIdempotent, and most calls of append only add to an array.
  So a call isn't guessed from its name when it is on an array, a set, a dictionary, a string or an optional.

  CallSiteEffectInferrer finds the type in the same file, from what is written: a type annotation, a literal or an
  initializer. It says nothing about these calls, rather than calling them idempotent. What they mean for the function
  is for others to work out.

  Rule: A collection's own methods aren't guessed

    Scenario: The methods, and the same names on another type
      Given the Swift file:
        """swift
        func fill(list: [Int], text: String, tags: Set<Int>, ages: [String: Int], queue: Queue) {
            list.append(1)
            list.insert(1, at: 0)
            text.append("x")
            text.insert("x", at: text.startIndex)
            tags.insert(1)
            tags.update(with: 1)
            ages.updateValue(1, forKey: "x")
            queue.append(1)
            queue.insert(1)
            queue.update(with: 1)
            queue.updateValue(1)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call              | effect        |
        | list.append       | none          |
        | list.insert       | none          |
        | text.append       | none          |
        | text.insert       | none          |
        | tags.insert       | none          |
        | tags.update       | none          |
        | ages.updateValue  | none          |
        | queue.append      | nonIdempotent |
        | queue.insert      | nonIdempotent |
        | queue.update      | nonIdempotent |
        | queue.updateValue | nonIdempotent |

    Scenario: A method that a package adds to a collection
      A longer name isn't guessed on any collection. A verb alone is, unless the collection has that method itself.

      Given the Swift file:
        """swift
        func deliver(letters: [Letter]) {
            letters.sendAll()
            letters.send()
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call            | effect        |
        | letters.sendAll | none          |
        | letters.send    | nonIdempotent |

  Rule: The type is found from what the file says

    Scenario: A parameter, a constant or variable, or the value itself
      Given the Swift file:
        """swift
        func fill(list: [Int], names: Array<String>, to other: [Int]) {
            list.append(1)
            names.append("x")
            other.append(1)
            var annotated: [Int] = load()
            annotated.append(1)
            var literal = [1]
            literal.append(1)
            var made = Array<Int>()
            made.append(1)
            [1].append(2)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call             | effect |
        | list.append      | none   |
        | names.append     | none   |
        | other.append     | none   |
        | load             | none   |
        | annotated.append | none   |
        | literal.append   | none   |
        | Array<Int>       | none   |
        | made.append      | none   |
        | [1].append       | none   |

    Scenario: A property of the type around the call, with or without self
      Given the Swift file:
        """swift
        final class Basket {
            var items: [Int]
            var queue: Queue
            func add() {
                items.append(1)
                self.items.append(1)
                self.queue.append(1)
            }
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call              | effect        |
        | items.append      | none          |
        | self.items.append | none          |
        | self.queue.append | nonIdempotent |

    Scenario: The nearest declaration before the call is the one that counts
      Even if it doesn't say what the type is, as with openQueue here.
      Given the Swift file:
        """swift
        func fill(items: [Int]) {
            jobs.append(1)
            var jobs: [Int] = []
            jobs.append(1)
            run {
                let items = openQueue()
                items.append(1)
            }
            items.append(1)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call         | effect        |
        | jobs.append  | nonIdempotent |
        | jobs.append  | none          |
        | run          | none          |
        | openQueue    | none          |
        | items.append | nonIdempotent |
        | items.append | none          |

    Scenario: What a variable without an annotation is made from
      Given the Swift file:
        """swift
        struct Index {
            var tags = Set<String>()
            func fill(list: [Int], ages: [String: [Int]]) {
                tags.insert("a")
                var short = [Int]()
                short.append(1)
                var copy = list
                copy.append(1)
                var found = ages["a"] ?? []
                found.append(1)
                var more = list + [1]
                more.append(1)
                let context = store.context
                context.insert(1)
                var loaded = load()
                loaded.append(1)
            }
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call           | effect        |
        | Set<String>    | none          |
        | tags.insert    | none          |
        | [Int]          | none          |
        | short.append   | none          |
        | copy.append    | none          |
        | found.append   | none          |
        | more.append    | none          |
        | context.insert | nonIdempotent |
        | load           | none          |
        | loaded.append  | nonIdempotent |

    Scenario: A part of another value
      A property is found if its type is declared in the same file.
      Given the Swift file:
        """swift
        struct Report {
            var lines: [String] = []
            var queue: Queue
        }

        func fill(archive: Archive) {
            var groups: [String: [Int]] = [:]
            groups["a", default: []].append(1)
            groups["a"]?.append(1)
            var report = Report()
            report.lines.append("x")
            report.queue.append("x")
            archive.lines.append("x")
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                            | effect        |
        | groups["a", default: []].append | none          |
        | groups["a"]?.append             | none          |
        | Report                          | none          |
        | report.lines.append             | none          |
        | report.queue.append             | nonIdempotent |
        | archive.lines.append            | nonIdempotent |

    Scenario: The value that reduce fills
      Given the Swift file:
        """swift
        func collect(names: [String]) {
            names.reduce(into: []) { $0.append($1) }
            names.reduce(into: Set<String>()) { found, name in found.insert(name) }
            lock.withLock { $0.append("x") }
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call          | effect        |
        | names.reduce  | none          |
        | $0.append     | none          |
        | names.reduce  | none          |
        | Set<String>   | none          |
        | found.insert  | none          |
        | lock.withLock | none          |
        | $0.append     | nonIdempotent |

  Rule: A collection that others see too is guessed like anything else

    Scenario: An inout parameter
      What is added to it is still there after the call, so a second call adds it again. A copy is the function's own.
      Given the Swift file:
        """swift
        func add(to list: inout [Int], state: inout State) {
            list.append(1)
            state.items.append(1)
            var copy = list
            copy.append(1)
        }
        struct State { var items: [Int] }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call               | effect        |
        | list.append        | nonIdempotent |
        | state.items.append | nonIdempotent |
        | copy.append        | none          |

    Scenario: A property of an object
      An object that is passed in is still there after the call. One that the function makes is its own.
      Given the Swift file:
        """swift
        final class Outbox {
            var pending: [String] = []
            @Published var sent: [String] = []
        }

        struct Form {
            @Binding var names: [String]
        }

        func queue(outbox: Outbox, form: Form) {
            outbox.pending.append("a")
            form.names.append("a")
            let draft = Outbox()
            draft.pending.append("b")
            var copy = outbox.pending
            copy.append("c")
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                  | effect        |
        | outbox.pending.append | nonIdempotent |
        | form.names.append     | nonIdempotent |
        | Outbox                | none          |
        | draft.pending.append  | none          |
        | copy.append           | none          |

    Scenario: A dictionary that is known only by its default value
      `default: []` says that an array is added to, but not whose dictionary it is in.
      Given the Swift file:
        """swift
        var handlers: [String: [Int]] = [:]

        func register(bus: Bus) {
            handlers["a", default: []].append(1)
            bus.waiters["a", default: []].append(1)
            lock.withLock { $0["a", default: []].append(1) }
            var groups = load()
            groups["a", default: []].append(1)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                                 | effect        |
        | handlers["a", default: []].append    | nonIdempotent |
        | bus.waiters["a", default: []].append | nonIdempotent |
        | lock.withLock                        | none          |
        | $0["a", default: []].append          | nonIdempotent |
        | load                                 | none          |
        | groups["a", default: []].append      | none          |
