Feature: What a closure writes to outside itself
  A closure that only reads what it captured can be made a function, with the captures as its parameters. One that
  writes to a capture can't, because the write is what it is for. PurityInferrer refutes such a closure among others
  (closures.feature), and also answers this question on its own, with the name of the capture that is written to.

  Each closure is named here by the constant it helps define. An empty cell means that no write was found.

  Rule: Only a write to a capture counts, whatever else the closure does

    Scenario: A side effect that isn't a write
      So a closure that isn't pure may still write to no capture.

      Given the Swift file:
        """swift
        let printed = { print($0) }
        let stamped = { ($0, Date()) }
        let summed = { total += $0 }
        let read = { limit - $0 }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure | writes to |
        | printed |           |
        | stamped |           |
        | summed  | total     |
        | read    |           |
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure | verdict |
        | printed | refuted |
        | stamped | refuted |
        | summed  | refuted |
        | read    | pure    |

    Scenario: A write that isn't the first reason for the verdict
      The verdict gives only one reason. The write is found all the same.

      Given the Swift file:
        """swift
        let logged = { print($0); total += $0 }
        let unwrapped = { label!.text = $0 }
        let awaited = { await store.save($0); count += 1 }
        """
      When the purity of every closure is inferred
      Then the verdicts are:
        | closure   | reason                                    |
        | logged    | references the side-effect marker `print` |
        | unwrapped | can trap: a force unwrap (`!`)            |
        | awaited   | writes to the captured `count`            |
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure   | writes to |
        | logged    | total     |
        | unwrapped | label     |
        | awaited   | count     |

  Rule: The name is that of the capture, not of what is changed in it

    Scenario: A property, an element, a type's own variable or a binding
      Given the Swift file:
        """swift
        let property = { self.cache[$0.key] = $0.value }
        let element = { cache[$0.key] = $0.value }
        let passed = { increment(&self.total) }
        let shared = { Counter.total += $0 }
        let binding = { _ in $isPresented.wrappedValue = true }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure  | writes to    |
        | property | self         |
        | element  | cache        |
        | passed   | self         |
        | shared   | Counter      |
        | binding  | $isPresented |

    Scenario: Of several, the first in the code
      Given the Swift file:
        """swift
        let assigned = { first = $0; second = $0 }
        let appended = { second.append($0); first = $0 }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure  | writes to |
        | assigned | first     |
        | appended | second    |

  Rule: What the closure binds itself is its own

    Scenario: Its parameters and variables
      Given the Swift file:
        """swift
        let shorthand = { $0.count = 1 }
        let inOut = { (total: inout Int) in total += 1 }
        let local = { (rows: [Int]) in
            var sum = 0
            for row in rows { sum += row }
            return sum
        }
        let nested = { (rows: [Int]) in rows.reduce(into: 0) { sum, row in sum += row } }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure   | writes to |
        | shorthand |           |
        | inOut     |           |
        | local     |           |
        | nested    |           |
        | nested    |           |

    Scenario: A name in the capture list is still a capture
      Given the Swift file:
        """swift
        let held = { [cache] in cache.count = $0 }
        let renamed = { [box = self.box] in box.count = $0 }
        let weakly = { [weak self] in self?.total = $0 }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure | writes to |
        | held    | cache     |
        | renamed | box       |
        | weakly  | self      |

    Scenario: Unwrapping gives the capture back with let, and copies it with var
      Given the Swift file:
        """swift
        let kept = { if let draft { draft.count = $0 } }
        let copied = { if var draft { draft.count = $0 } }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure | writes to |
        | kept    | draft     |
        | copied  |           |

  Rule: A write inside a nested closure or function is the outer closure's too

    Scenario: A nested closure, whether or not it is called, and a function
      Given the Swift file:
        """swift
        let summed = { (rows: [Int]) in rows.forEach { total += $0 } }
        let made = {
            let add = { total += 1 }
            return add
        }
        let helped = { (row: Int) in
            func add() { total += row }
            add()
        }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure | writes to |
        | summed  | total     |
        | summed  | total     |
        | made    | total     |
        | add     | total     |
        | helped  | total     |

  Rule: Where only a declaration or a type could tell, the spelling decides

    Scenario: An operator that ends in = is taken for an assignment
      The standard library's comparisons, such as <= and ~=, are not.

      Given the Swift file:
        """swift
        let merged = { total |>= $0 }
        let compared = { total <= $0 }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure  | writes to |
        | merged   | total     |
        | compared |           |

    Scenario: A method counts if it has the name of a mutating one in the standard library
      Given the Swift file:
        """swift
        let appended = { stack.append($0) }
        let pushed = { stack.push($0) }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure  | writes to |
        | appended | stack     |
        | pushed   |           |

  Rule: Some writes aren't seen yet

    # A name that is bound anywhere in the closure counts as its own everywhere in it:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/67
    @wip
    Scenario Outline: A write to total, with another total in <place>
      Given the Swift file:
        """swift
        let summed = { (row: Int?) in <code> }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure | writes to |
        | summed  | total     |

      Examples:
        | place             | code                                                            |
        | a block that ends | do { var total = 0; total += 1 }; total += 1                    |
        | another case      | switch row { case let total?: use(total); case nil: total = 0 } |
        | a nested function | func twice(_ total: Int) -> Int { total * 2 }; total = twice(1) |

    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/109
    @wip
    Scenario: A write to a captured object through a local name for it
      A let that holds a struct can't be written through, so cache is an object here.

      Given the Swift file:
        """swift
        let counted = {
            let cache = self.cache
            cache.count = $0
        }
        """
      When captured writes are looked for in every closure
      Then the captured writes are:
        | closure | writes to |
        | counted | self      |
