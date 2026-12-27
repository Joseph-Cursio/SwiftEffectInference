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

  Rule: Known gaps, where a collection isn't recognised

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/65
    @wip
    Scenario Outline: Not recognised: <collection>
      Given the Swift file:
        """swift
        struct Index {
            var tags = ["x"]
            func fill(list: [Int]) {
                var groups: [String: [Int]] = [:]
                <code>
            }
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call   | effect |
        | <call> | none   |

      Examples:
        | collection                    | code                               | call                            |
        | a value in a dictionary       | groups["a", default: []].append(1) | groups["a", default: []].append |
        | a copy of another variable    | var copy = list; copy.append(1)    | copy.append                     |
        | a property with no annotation | tags.append("y")                   | tags.append                     |
        | a member of another value     | report.lines.append(1)             | report.lines.append             |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/65
    @wip
    Scenario: Not recognised: an array made with the short form of its type
      Given the Swift file:
        """swift
        func fill() {
            var list = [Int]()
            list.append(1)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call        | effect |
        | [Int]       | none   |
        | list.append | none   |
