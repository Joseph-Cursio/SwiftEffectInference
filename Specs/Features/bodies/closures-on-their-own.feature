Feature: Closures that run on their own
  A closure given to Task runs apart from the function around it, and can be repeated or cancelled apart from it. So
  what it does isn't counted for that function, as calls.feature shows.

  A tool that goes through function bodies itself has to stop at the same closures, or its answers won't agree with the
  library's. EscapingClosurePolicy tells it which those are: it says of one closure whether it runs on its own.

  Rule: A closure given to Task, a task group or SwiftUI's task runs on its own

    Scenario: Task in its many spellings, and SwiftUI's task
      Given the Swift file:
        """swift
        let plain = Task { charge() }
        let labelled = Task(priority: .low, operation: { charge() })
        let typed = Task<Void, Never> { charge() }
        let spelled = Task.init { charge() }
        let detached = Task.detached { charge() }
        let immediate = Task.immediate { charge() }
        let view = Text("Paid").task { charge() }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure   | on its own |
        | plain     | yes        |
        | labelled  | yes        |
        | typed     | yes        |
        | spelled   | yes        |
        | detached  | yes        |
        | immediate | yes        |
        | view      | yes        |

    # withTaskGroup waits for its tasks, so a second run of the function does all of it again. Should it count?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93
    @undecided
    Scenario: The closure of a task group is said to run on its own too
      Given the Swift file:
        """swift
        let group = await withTaskGroup(of: Void.self) { group in charge() }
        let throwing = try await withThrowingTaskGroup(of: Void.self) { group in charge() }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure  | on its own |
        | group    | yes        |
        | throwing | yes        |

    # Whoever writes the type on the left gets another answer than for Task { charge() }, though it is the same task.
    # A child task that
    # is added to a group gets that other answer too. Should both be recognised?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93
    @undecided
    Scenario: A task whose type is written on the constant, or that is added to a group, isn't recognised
      Given the Swift file:
        """swift
        let payment: Task<Void, Never> = .init { charge() }
        let child: Void = group.addTask { charge() }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure | on its own |
        | payment | no         |
        | child   | no         |

  Rule: Every other closure is part of the code around it

    Scenario: One that is called right away, or kept for later
      Given the Swift file:
        """swift
        let receipts = orders.map { order in charge(order) }
        let paid = withAnimation { charge() }
        let later = { charge() }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure  | on its own |
        | receipts | no         |
        | paid     | no         |
        | later    | no         |

    Scenario: Inside a task's closure, the nearest call around a closure decides
      So a tool that asks only about receipts isn't told that it is in a task: it has to ask about the outer closure as
      well, and stop there. later gets a yes, though it starts no task, because the nearest call around it is Task.

      Given the Swift file:
        """swift
        let payments = Task {
            let receipts = orders.map { order in charge(order) }
            let later = { charge() }
        }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure  | on its own |
        | payments | yes        |
        | receipts | no         |
        | later    | yes        |

    # Each of these runs later, much like Task { }. Should they be on the list?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93
    @undecided
    Scenario: One that runs later without a task
      Given the Swift file:
        """swift
        let queued: Void = DispatchQueue.main.async { charge() }
        let view = Text("Paid").onAppear { charge() }
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in charge() }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure | on its own |
        | queued  | no         |
        | view    | no         |
        | timer   | no         |

  Rule: Only the name of the call decides

    # What such a closure does is left out of the function around it, so a charge in it isn't seen. Should task and
    # detached count only on what can be a view or Task?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93
    @undecided
    Scenario: Any function called task or detached is taken for one that starts a task
      The names init and immediate say little by themselves, so they count only after Task.

      Given the Swift file:
        """swift
        let chore = planner.task { charge() }
        let house = Building.detached { charge() }
        let payment = Payment.immediate { charge() }
        let order = Order.init { charge() }
        """
      When every closure is checked for running on its own
      Then the closures that run on their own are:
        | closure | on its own |
        | chore   | yes        |
        | house   | yes        |
        | payment | no         |
        | order   | no         |
