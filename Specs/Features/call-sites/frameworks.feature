Feature: Calls of well-known frameworks
  save says little by itself, but in a file that uses Fluent, user.save(on: db) writes to a database.
  CallSiteEffectInferrer knows some calls of a few frameworks, and what effect they have.

  A project can have a JSONDecoder of its own, so a framework's rules count only in a file that imports it.

  Rule: A framework's rules need its import

    Scenario: Without the import, nothing is known
      Given the Swift file:
        """swift
        JSONDecoder()
        decoder.decode(Note.self, from: data)
        user.save(on: db)
        requestCounter.increment()
        router.get("notes")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                     | effect |
        | JSONDecoder              | none   |
        | decoder.decode           | none   |
        | user.save                | none   |
        | requestCounter.increment | none   |
        | router.get               | none   |

    Scenario Outline: <import> counts as an import of FluentKit
      Fluent hands on everything in FluentKit, and most projects import that. An #if isn't worked out, so an import
      inside one counts.

      Given the Swift file:
        """swift
        #if os(Linux)
        <import>
        #endif
        func keep() { user.save(on: db) }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call      | effect        | reason                             |
        | os        | none          |                                    |
        | user.save | nonIdempotent | from the FluentKit ORM verb `save` |

      Examples:
        | import                       |
        | import FluentKit             |
        | import Fluent                |
        | @testable import FluentKit   |
        | import class FluentKit.Model |

    # Each of these modules hands on everything in FluentKit too, so a file needs no other import to save and delete.
    # Today nothing is guessed about these calls, and a tool stays silent about a handler that saves an order twice:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/118
    @wip
    Scenario Outline: <module> counts as an import of FluentKit too
      Given the Swift file:
        """swift
        import <module>
        order.save(on: db)
        order.delete(on: db)
        Order.query(on: db)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call         | effect        | reason                                        |
        | order.save   | nonIdempotent | from the FluentKit ORM verb `save`            |
        | order.delete | nonIdempotent | from the FluentKit ORM verb `delete`          |
        | Order.query  | idempotent    | from the FluentKit query-builder read `query` |

      Examples:
        | module               |
        | FluentPostgresDriver |
        | FluentMySQLDriver    |
        | FluentSQLiteDriver   |
        | FluentSQL            |

    Scenario: Swift's own Task.sleep needs none
      Waiting twice takes longer, and changes nothing.

      Given the Swift file:
        """swift
        Task.sleep(for: delay)
        thread.sleep(for: delay)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call         | effect     | reason                                           |
        | Task.sleep   | idempotent | from the SwiftConcurrency primitive `Task.sleep` |
        | thread.sleep | none       |                                                  |

  Rule: Each framework has its own calls

    Scenario: Foundation, whose coders and Data can be made and used again
      A coder is anything with encoder or decoder in its name. Data has to stand alone, as another module or type can
      have one too.

      Given the Swift file:
        """swift
        import Foundation
        JSONDecoder()
        JSONEncoder.init()
        PropertyListDecoder()
        PropertyListEncoder()
        Data()
        Archive.Data()
        decoder.decode(Note.self, from: data)
        jsonEncoder.encode(note)
        note.encode(to: container)
        DateFormatter()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                | effect     | reason                                                          |
        | JSONDecoder         | idempotent | from the known-idempotent Foundation type `JSONDecoder`         |
        | JSONEncoder.init    | idempotent | from the known-idempotent Foundation type `JSONEncoder`         |
        | PropertyListDecoder | idempotent | from the known-idempotent Foundation type `PropertyListDecoder` |
        | PropertyListEncoder | idempotent | from the known-idempotent Foundation type `PropertyListEncoder` |
        | Data                | idempotent | from the known-idempotent Foundation type `Data`                |
        | Archive.Data        | none       |                                                                 |
        | decoder.decode      | idempotent | from codec-pattern receiver `decoder.decode`                    |
        | jsonEncoder.encode  | idempotent | from codec-pattern receiver `jsonEncoder.encode`                |
        | note.encode         | none       |                                                                 |
        | DateFormatter       | none       |                                                                 |

    Scenario: Fluent, which reads and writes a database
      save and delete count only when they are called on something.

      Given the Swift file:
        """swift
        import FluentKit
        user.save(on: request)
        user.delete(on: request)
        save(user)
        request.db(name)
        User.query(on: request)
        users.filter(isActive)
        users.first()
        users.all()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call         | effect        | reason                                         |
        | user.save    | nonIdempotent | from the FluentKit ORM verb `save`             |
        | user.delete  | nonIdempotent | from the FluentKit ORM verb `delete`           |
        | save         | none          |                                                |
        | request.db   | idempotent    | from the FluentKit query-builder read `db`     |
        | User.query   | idempotent    | from the FluentKit query-builder read `query`  |
        | users.filter | idempotent    | from the FluentKit query-builder read `filter` |
        | users.first  | idempotent    | from the FluentKit query-builder read `first`  |
        | users.all    | idempotent    | from the FluentKit query-builder read `all`    |

    # Vapor controllers usually set up their routes on a group. Should post be recognised there as it is on app, or not be
    # guessed about at all?
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/120
    @undecided
    Scenario: Vapor's route for a POST request is only known on app
      Given the Swift file:
        """swift
        import Vapor
        app.post("orders", use: create)
        routes.get("orders", use: index)
        routes.post("orders", use: create)
        orders.post(use: create)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call        | effect        | reason                               |
        | app.post    | idempotent    | from the Vapor primitive `app.post`  |
        | routes.get  | none          |                                      |
        | routes.post | nonIdempotent | from the callee name `post`          |
        | orders.post | nonIdempotent | from the callee name `post`          |

    Scenario: Metrics, whose measurements are observational
      Like a logger, a metric is known by its name.

      Given the Swift file:
        """swift
        import Metrics
        requestCounter.increment()
        requestCounter.decrement()
        loadGauge.record(1)
        activeMeter.observe(1)
        requestTimer.recordNanoseconds(1)
        sizeRecorder.record(1)
        requestTimer.startTimer()
        requestTimer.reset()
        stats.record(1)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                           | effect        | reason                                                          |
        | requestCounter.increment       | observational | from metric-primitive receiver `requestCounter.increment`       |
        | requestCounter.decrement       | observational | from metric-primitive receiver `requestCounter.decrement`       |
        | loadGauge.record               | observational | from metric-primitive receiver `loadGauge.record`               |
        | activeMeter.observe            | observational | from metric-primitive receiver `activeMeter.observe`            |
        | requestTimer.recordNanoseconds | observational | from metric-primitive receiver `requestTimer.recordNanoseconds` |
        | sizeRecorder.record            | observational | from metric-primitive receiver `sizeRecorder.record`            |
        | requestTimer.startTimer        | observational | from metric-primitive receiver `requestTimer.startTimer`        |
        | requestTimer.reset             | none          |                                                                 |
        | stats.record                   | none          |                                                                 |

    Scenario: Hummingbird, which reads requests and sets up routes
      A route is set up once, when the server starts. This is about the call that does so, not about its closure.

      Given the Swift file:
        """swift
        import Hummingbird
        router.get("notes")
        router.post("notes")
        router.put("notes")
        router.patch("notes")
        router.delete("notes")
        request.decode(Note.self)
        context.parameters.require("id")
        context.parameters.get("id")
        queryParameters.get("page")
        HTTPError(status)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                       | effect     | reason                                                 |
        | router.get                 | idempotent | from the Hummingbird primitive `router.get`            |
        | router.post                | idempotent | from the Hummingbird primitive `router.post`           |
        | router.put                 | idempotent | from the Hummingbird primitive `router.put`            |
        | router.patch               | idempotent | from the Hummingbird primitive `router.patch`          |
        | router.delete              | idempotent | from the Hummingbird primitive `router.delete`         |
        | request.decode             | idempotent | from the Hummingbird primitive `request.decode`        |
        | context.parameters.require | idempotent | from the Hummingbird primitive `parameters.require`    |
        | context.parameters.get     | idempotent | from the Hummingbird primitive `parameters.get`        |
        | queryParameters.get        | idempotent | from the Hummingbird primitive `queryParameters.get`   |
        | HTTPError                  | idempotent | from the known-idempotent Hummingbird type `HTTPError` |

    Scenario: Vapor, which sets up routes on app
      Given the Swift file:
        """swift
        import Vapor
        app.get("notes")
        app.post("notes")
        app.put("notes")
        app.patch("notes")
        app.delete("notes")
        app.register(collection: notes)
        request.parameters.get("id")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                   | effect     | reason                                    |
        | app.get                | idempotent | from the Vapor primitive `app.get`        |
        | app.post               | idempotent | from the Vapor primitive `app.post`       |
        | app.put                | idempotent | from the Vapor primitive `app.put`        |
        | app.patch              | idempotent | from the Vapor primitive `app.patch`      |
        | app.delete             | idempotent | from the Vapor primitive `app.delete`     |
        | app.register           | idempotent | from the Vapor primitive `app.register`   |
        | request.parameters.get | idempotent | from the Vapor primitive `parameters.get` |

    Scenario Outline: <module>
      Given the Swift file:
        """swift
        import <module>
        <call>(value)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call   | effect     | reason   |
        | <call> | idempotent | <reason> |

      Examples: Making a value
        | module          | call                   | reason                                                                  |
        | NIOCore         | ByteBuffer             | from the known-idempotent NIOCore type `ByteBuffer`                     |
        | NIOCore         | ByteBufferAllocator    | from the known-idempotent NIOCore type `ByteBufferAllocator`            |
        | AWSLambdaEvents | ALBTargetGroupResponse | from the known-idempotent AWSLambdaEvents type `ALBTargetGroupResponse` |
        | AWSLambdaEvents | APIGatewayResponse     | from the known-idempotent AWSLambdaEvents type `APIGatewayResponse`     |
        | AWSLambdaEvents | APIGatewayV2Response   | from the known-idempotent AWSLambdaEvents type `APIGatewayV2Response`   |

      Examples: Answering a request
        | module           | call                  | reason                                                      |
        | AWSLambdaRuntime | outputWriter.write    | from the AWSLambdaRuntime primitive `outputWriter.write`    |
        | AWSLambdaRuntime | responseWriter.write  | from the AWSLambdaRuntime primitive `responseWriter.write`  |
        | AWSLambdaRuntime | responseWriter.finish | from the AWSLambdaRuntime primitive `responseWriter.finish` |
        | HttpPipeline     | writeStatus           | from the HttpPipeline pipeline primitive `writeStatus`      |
        | HttpPipeline     | respond               | from the HttpPipeline pipeline primitive `respond`          |

  Rule: A framework's rule comes before the verbs, and only for exactly the call it knows

    Scenario: post, register and send aren't taken for the verbs
      In the Composable Architecture, send is a closure's parameter that hands an action to the reducer.

      Given the Swift file:
        """swift
        import ComposableArchitecture
        import Vapor
        app.post("notes")
        client.post("notes")
        app.register(collection: notes)
        application.register(collection: notes)
        send(action)
        sendEmail(letter)
        mailer.send(letter)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                 | effect        | reason                                                             |
        | app.post             | idempotent    | from the Vapor primitive `app.post`                                |
        | client.post          | nonIdempotent | from the callee name `post`                                        |
        | app.register         | idempotent    | from the Vapor primitive `app.register`                            |
        | application.register | nonIdempotent | from the callee name `register`                                    |
        | send                 | idempotent    | from the ComposableArchitecture closure-parameter primitive `send` |
        | sendEmail            | nonIdempotent | from the callee-name prefix `send` (in `sendEmail`)                |
        | mailer.send          | nonIdempotent | from the callee name `send`                                        |

    # The reason names one of the two at random, so this shows only the effect:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/83
    Scenario: A call that two frameworks share
      Given the Swift file:
        """swift
        import Hummingbird
        import Vapor
        parameters.get("id")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call           | effect     |
        | parameters.get | idempotent |

    Scenario: send on a receiver without a name of its own isn't the closure's
      Given the Swift file:
        """swift
        import ComposableArchitecture
        makeMailer().send(letter)
        mailers[0].send(letter)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call              | effect        |
        | makeMailer().send | nonIdempotent |
        | makeMailer        | none          |
        | mailers[0].send   | nonIdempotent |

    Scenario: save and delete at the end of a chain, or on an optional
      Given the Swift file:
        """swift
        import Fluent
        User(name: "x").save(on: request)
        User.query(on: request).delete()
        user?.save(on: request)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                           | effect        |
        | User(name: "x").save           | nonIdempotent |
        | User                           | none          |
        | User.query(on: request).delete | nonIdempotent |
        | User.query                     | idempotent    |
        | user?.save                     | nonIdempotent |

    Scenario: Another word with a metric's name in it isn't a metric
      The word parameter has meter in it.

      Given the Swift file:
        """swift
        import Metrics
        parameter.record(value)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call             | effect |
        | parameter.record | none   |

  Rule: A project can choose which frameworks' rules it wants

    Scenario: Only those are used, and only where they are imported
      The verbs and the loggers belong to no framework, so they always count. Task.sleep is under SwiftConcurrency.

      Given only the rules for "FluentKit, Vapor" are turned on
      And the Swift file:
        """swift
        import Fluent
        import Foundation
        user.save(on: db)
        JSONDecoder()
        app.get("notes")
        Task.sleep(for: delay)
        send(letter)
        logger.info("x")
        """
      When the effect of every call is inferred
      Then the calls are:
        | call        | effect        |
        | user.save   | nonIdempotent |
        | JSONDecoder | none          |
        | app.get     | none          |
        | Task.sleep  | none          |
        | send        | nonIdempotent |
        | logger.info | observational |

    Scenario: None at all
      Given only the rules for "" are turned on
      And the Swift file:
        """swift
        import Foundation
        JSONDecoder()
        Task.sleep(for: delay)
        send(letter)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call        | effect        |
        | JSONDecoder | none          |
        | Task.sleep  | none          |
        | send        | nonIdempotent |
