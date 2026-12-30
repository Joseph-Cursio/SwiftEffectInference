Feature: Which request handlers are safe to run twice
  A server can get the same request twice: a customer taps again, or a queue delivers a message again to be sure. A
  handler that saves an order or sends a letter then does it twice. A linter that warns about this follows effects
  through the project, and reads idempotent or observational as safe to repeat, nonIdempotent as unsafe, and none as
  not known.

  Most projects have no annotations. Then every answer rests on guesses from the names of calls, and on what the
  library knows about the frameworks that a file imports.

  Rule: One call that is known to be unsafe is enough
    Only what runs in a task of its own is left out: calls.feature says which closures those are.

    Scenario: With Vapor and Fluent, reading counts as safe, and saving, updating, deleting and posting as unsafe
      Setting the same field again does no harm, but update counts as unsafe by its name, so ship is a false alarm.

      Given the Swift file:
        """swift
        import Fluent
        import Vapor

        func list(req: Request) async throws -> [Order] {
            req.logger.info("listing orders")
            return try await Order.query(on: req.db).all()
        }
        func open(req: Request) async throws -> Order {
            let order = try req.content.decode(Order.self)
            try await order.save(on: req.db)
            return order
        }
        func cancel(req: Request) async throws -> HTTPStatus {
            let order = try await Order.query(on: req.db).first()
            try await order?.delete(on: req.db)
            return .noContent
        }
        func ship(req: Request) async throws -> HTTPStatus {
            let order = try await Order.query(on: req.db).first()
            order?.isShipped = true
            try await order?.update(on: req.db)
            return .ok
        }
        func notify(req: Request) async throws -> ClientResponse {
            try await req.client.post("https://mail.example.com/letters")
        }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on |
        | list     | idempotent    | a guess  |
        | open     | nonIdempotent | a guess  |
        | cancel   | nonIdempotent | a guess  |
        | ship     | nonIdempotent | a guess  |
        | notify   | nonIdempotent | a guess  |

    Scenario: With Hummingbird, reading the request is safe, and creating something isn't
      Given the Swift file:
        """swift
        import Hummingbird

        struct OrderController {
            @Sendable func preview(request: Request, context: AppContext) async throws -> Order {
                try await request.decode(as: Order.self, context: context)
            }
            @Sendable func open(request: Request, context: AppContext) async throws -> Order {
                let order = try await request.decode(as: Order.self, context: context)
                return try await orders.create(order)
            }
        }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on |
        | preview  | idempotent    | a guess  |
        | open     | nonIdempotent | a guess  |

    Scenario: In a Lambda function, reading the event is safe, and sending or publishing isn't
      A queue delivers a message at least once, so these handlers do get the same one again.

      Given the Swift file:
        """swift
        import AWSLambdaEvents
        import AWSLambdaRuntime
        import Foundation

        let decoder = JSONDecoder()

        func count(_ event: SQSEvent, context: LambdaContext) async throws {
            let orders = try event.records.map { try decoder.decode(Order.self, from: Data($0.body.utf8)) }
            context.logger.info("\(orders.count) orders")
        }
        func welcome(_ event: SQSEvent, context: LambdaContext) async throws {
            for record in event.records {
                let customer = try decoder.decode(Customer.self, from: Data(record.body.utf8))
                try await mail.sendEmail(to: customer.address)
            }
        }
        func announce(_ event: SQSEvent, context: LambdaContext) async throws {
            context.logger.info("announcing")
            try await topic.publish(event.records.count)
        }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on |
        | count    | idempotent    | a guess  |
        | welcome  | nonIdempotent | a guess  |
        | announce | nonIdempotent | a guess  |

  Rule: A call it doesn't know is left out, until the author says what it does

    # All three handlers cook the meal again when the request comes again. Should the last two be called safe, when the
    # library knows nothing about cook? Nothing in the answer says that a call was left out.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/91
    @undecided
    Scenario: Logging or reading beside an unknown call makes a handler look safe
      Given the Swift file:
        """swift
        import Fluent
        import Vapor

        func cookPizza(req: Request) async throws -> HTTPStatus {
            try await kitchen.cook("pizza")
            return .ok
        }
        func cookAndLog(req: Request) async throws -> HTTPStatus {
            req.logger.info("cooking")
            try await kitchen.cook("pizza")
            return .ok
        }
        func cookOrder(req: Request) async throws -> HTTPStatus {
            let order = try await Order.query(on: req.db).first()
            try await kitchen.cook(order?.dish)
            return .ok
        }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function   | effect        | rests on |
        | cookPizza  | none          |          |
        | cookAndLog | observational | a guess  |
        | cookOrder  | idempotent    | a guess  |

    Scenario: One annotation on the called function makes all of them unsafe
      It can be in another file, and the call can go through a function of the project's own, as in cookOrder.

      Given the Swift file:
        """swift
        import Fluent
        import Vapor

        func cookPizza(req: Request) async throws -> HTTPStatus {
            try await kitchen.cook("pizza")
            return .ok
        }
        func cookAndLog(req: Request) async throws -> HTTPStatus {
            req.logger.info("cooking")
            try await kitchen.cook("pizza")
            return .ok
        }
        func cookOrder(req: Request) async throws -> HTTPStatus {
            let order = try await Order.query(on: req.db).first()
            try await prepare(order)
            return .ok
        }
        """
      And another Swift file:
        """swift
        struct Kitchen {
            @NonIdempotent func cook(_ dish: String?) async throws { try await oven.bake(dish) }
        }
        func prepare(_ order: Order?) async throws { try await kitchen.cook(order?.dish) }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function   | effect        | depth | rests on     |
        | cookPizza  | nonIdempotent | 1     | declarations |
        | cookAndLog | nonIdempotent | 1     | declarations |
        | cookOrder  | nonIdempotent | 2     | declarations |
        | cook       | none          |       |              |
        | prepare    | nonIdempotent | 1     | declarations |

    Scenario: An annotation can also say that a call is safe, or safe with the same key
      Without the annotation, sendReceipt would count as unsafe by its name. A handler that pays is safe to repeat only
      if it gives the same order number again, which the library doesn't check.

      Given the Swift file:
        """swift
        import Vapor

        func receipt(req: Request) async throws -> HTTPStatus {
            try await shop.sendReceipt(order: 7)
            return .ok
        }
        func checkOut(req: Request) async throws -> HTTPStatus {
            req.logger.info("paying")
            try await shop.pay(20, order: 7)
            try await shop.sendReceipt(order: 7)
            return .ok
        }
        """
      And another Swift file:
        """swift
        struct Shop {
            @Idempotent func sendReceipt(order: Int) async throws {}
            @ExternallyIdempotent(by: "order") func pay(_ amount: Int, order: Int) async throws {}
        }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function    | effect                          | rests on     |
        | receipt     | idempotent                      | declarations |
        | checkOut    | externallyIdempotent(by: order) | declarations |
        | sendReceipt | none                            |              |
        | pay         | none                            |              |

  Rule: A handler written where its route is set up has no answer of its own

    # Setting up a route doesn't run its closure. Should what the closure does be left out of routes, as it is for
    # Task { }? Then a tool that wants to know has to look at the calls in each closure itself.
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/93
    @undecided
    Scenario: What it does counts for the function that sets up the routes
      Given the Swift file:
        """swift
        import Fluent
        import Vapor

        func routes(_ app: Application) {
            app.get("orders") { req in try await Order.query(on: req.db).all() }
            app.post("orders") { req in
                try await Order(dish: "pizza").save(on: req.db)
                return HTTPStatus.created
            }
        }
        """
      When effects are followed from function to function
      Then the bodies give:
        | function | effect        | rests on |
        | routes   | nonIdempotent | a guess  |
