Feature: Purity of a closure
  PurityInferrer judges a closure as it does a function, because much of the pure logic in Swift has no name: a filter's
  predicate or a sort's comparator is a function in everything but syntax. Two things differ. A closure can write to
  what it captured, which refutes it. And a closure rarely writes `throws` or `async`, because Swift infers them from
  its body, so the body is read for them too. There is no "pure but partial" for a closure: one that throws is refuted.

  Each closure is named here by the constant it helps define.

  Rule: A closure is refuted for what would refute a function, and for writing to what it captured

    Scenario: A comparator, and a closure that only reads a capture, are pure
      A capture that is only read would become a parameter if the closure were made a function.

      Given the Swift file:
        """swift
        let sorted = items.sorted { $0.name < $1.name }
        let children = files.filter { file in file.path.hasPrefix(currentPath) }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure  | verdict | reason |
        | sorted   | pure    |        |
        | children | pure    |        |

    Scenario: A side effect, nondeterminism, a trap and a write to a capture refute
      Given the Swift file:
        """swift
        let logged = items.map { print($0) }
        let ids = items.map { _ in UUID() }
        let names = items.map { $0.name! }
        let running = items.map { total += $0.size }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                      |
        | logged  | refuted | references the side-effect marker `print`   |
        | ids     | refuted | references the nondeterminism marker `UUID` |
        | names   | refuted | can trap: a force unwrap (`!`)              |
        | running | refuted | assigns to the captured `total`             |

  Rule: A closure that throws is refuted, whether or not it says so

    Scenario: A closure that writes throws
      Given the Swift file:
        """swift
        let parsed = texts.map { (text: String) throws -> Int in try parse(text) }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                                |
        | parsed  | refuted | declares `throws`, so it is not total over its domain |

    Scenario: A closure that throws without writing throws
      Swift infers throws for each of these. The error comes from a callee, whose other effects can't be seen either,
      or is the closure's own.

      Given the Swift file:
        """swift
        let parsed = try texts.map { try parse($0) }
        let ran = try tools.map { tool in try tool.process.run() }
        let checked = try texts.map { text in
            guard let value = Int(text) else { throw ParseError.bad }
            return value
        }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                                               |
        | parsed  | refuted | propagates an error out of a callee (`try`)                          |
        | ran     | refuted | propagates an error out of a callee (`try`)                          |
        | checked | refuted | throws an error it doesn't catch, so it is not total over its domain |

    Scenario: A closure that handles every error doesn't throw
      Given the Swift file:
        """swift
        let optional = texts.map { try? parse($0) }
        let defaulted = texts.map { text in
            do { return try parse(text) } catch { return 0 }
        }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure   | verdict |
        | optional  | pure    |
        | defaulted | pure    |

    Scenario: A catch that takes only some errors, or throws again, lets the closure throw
      Given the Swift file:
        """swift
        let some = try texts.map { text in
            do { return try parse(text) } catch is ParseError { return 0 }
        }
        let again = try texts.map { text in
            do { return try parse(text) } catch { throw ReadError(error) }
        }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                                               |
        | some    | refuted | propagates an error out of a callee (`try`)                          |
        | again   | refuted | throws an error it doesn't catch, so it is not total over its domain |

  Rule: A closure that suspends is refuted, whether or not it says so

    Scenario: A closure that awaits
      Handling an error doesn't undo the waiting.

      Given the Swift file:
        """swift
        let declared = { (id: Int) async -> Int in id }
        let fetched = { (id: Int) in await fetch(id) }
        let attempted = { (id: Int) in try? await fetch(id) }
        let started = { (id: Int) in
            async let page = fetch(id)
            return id
        }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure   | verdict | reason                                                 |
        | declared  | refuted | declares `async`                                       |
        | fetched   | refuted | suspends (`await`), so it is `async` without saying so |
        | attempted | refuted | suspends (`await`), so it is `async` without saying so |
        | started   | refuted | suspends (`await`), so it is `async` without saying so |

  Rule: An error or an await inside a nested closure is the nested closure's own

    Scenario: A closure that only declares a throwing one
      Given the Swift file:
        """swift
        let holder = items.map { item in
            let parser = { try parse(item) }
            return item.name
        }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                      |
        | holder  | pure    |                                             |
        | parser  | refuted | propagates an error out of a callee (`try`) |

  Rule: A reason that names what the closure does comes before an effect Swift infers

    Scenario: A closure with both
      Given the Swift file:
        """swift
        let logged = try texts.map { text in print(text); return try parse(text) }
        let summed = try texts.map { text in total += try parse(text) }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict | reason                                    |
        | logged  | refuted | references the side-effect marker `print` |
        | summed  | refuted | assigns to the captured `total`           |
