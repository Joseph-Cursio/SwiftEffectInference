Feature: Unsafe calls that aren't recognised
  Charging a card twice is about the worst thing a second run can do, but charge isn't one of the verbs that
  names.feature lists. For a call it doesn't recognise, the library says nothing: none in these tables means that it
  doesn't know, never that the call is safe.

  The list of verbs is short on purpose, as a wrong warning bothers people who asked for nothing. These scenarios show
  what that leaves out in a shop, and what an author can do about it.

  Rule: A call is recognised by its verb, not by what it does to money or stock

    # Should these count as nonIdempotent? A second charge or transfer costs somebody money. But a phone charges its
    # battery too, and a method may take a key that keeps a second call from doing anything. Today a tool can't warn:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127
    @undecided
    Scenario: Nothing is said about charge, transfer, withdraw and the like
      Given the Swift file:
        """swift
        card.charge(price)
        bank.transfer(amount, to: seller)
        account.withdraw(amount)
        account.deposit(amount)
        card.refund(price)
        voucher.redeem()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call             | effect |
        | card.charge      | none   |
        | bank.transfer    | none   |
        | account.withdraw | none   |
        | account.deposit  | none   |
        | card.refund      | none   |
        | voucher.redeem   | none   |

    Scenario: With a verb from the list in front, the same things are recognised
      Given the Swift file:
        """swift
        stripe.createCharge(price)
        bank.sendTransfer(amount)
        shop.submitPayment(price)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                | effect        | reason                                                    |
        | stripe.createCharge | nonIdempotent | from the callee-name prefix `create` (in `createCharge`)  |
        | bank.sendTransfer   | nonIdempotent | from the callee-name prefix `send` (in `sendTransfer`)    |
        | shop.submitPayment  | nonIdempotent | from the callee-name prefix `submit` (in `submitPayment`) |

    # Should these count? A second decrement takes one more from the stock, and a second dispatch does the job twice.
    # But some apps dispatch an action to their own state, and many counters are just a function's own number:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127
    @undecided
    Scenario: Nothing is said about decrement, increment, dispatch and produce, while enqueue is recognised
      Given the Swift file:
        """swift
        stock.decrement()
        stock.increment()
        jobs.dispatch(reminder)
        broker.produce(event)
        jobs.enqueue(reminder)
        """
      When the effect of every call is inferred
      Then the calls are:
        | call            | effect        |
        | stock.decrement | none          |
        | stock.increment | none          |
        | jobs.dispatch   | none          |
        | broker.produce  | none          |
        | jobs.enqueue    | nonIdempotent |

  Rule: What an SQL statement does isn't looked at

    # Should the statement be read, where it is written out? An INSERT adds a second row on a second run, while a SELECT
    # changes nothing, and today both get the same answer:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127
    @undecided
    Scenario: An INSERT and a SELECT look the same
      Given the Swift file:
        """swift
        database.execute("INSERT INTO orders (item) VALUES ('tea')")
        database.execute("SELECT * FROM orders")
        sql.raw("INSERT INTO orders (item) VALUES ('tea')").run()
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                                                    | effect |
        | database.execute                                        | none   |
        | database.execute                                        | none   |
        | sql.raw("INSERT INTO orders (item) VALUES ('tea')").run | none   |
        | sql.raw                                                 | none   |

    # Today connection.query is called idempotent, "from the FluentKit query-builder read `query`", because the file
    # imports Fluent. But Fluent's own query names a model, as in Order.query(on: database) or
    # database.query(Order.self). This one adds an order each time it runs, and a tool that trusts the answer lets it be
    # repeated:
    # https://github.com/Joseph-Cursio/SwiftEffectInference/issues/127
    @wip
    Scenario: In a file that uses Fluent, a query on a plain connection isn't taken for one of Fluent's
      Given the Swift file:
        """swift
        import Fluent
        import PostgresNIO

        func addOrder(statement: PostgresQuery) {
            connection.query(statement)
        }
        func orders() {
            Order.query(on: database).all()
            database.query(Order.self)
        }
        """
      When the effect of every call is inferred
      Then the calls are:
        | call                          | effect     |
        | connection.query              | none       |
        | Order.query(on: database).all | idempotent |
        | Order.query                   | idempotent |
        | database.query                | idempotent |

  Rule: An author can say what the library can't know

    Scenario: A function of your own around the call, with its effect declared, makes its callers unsafe too
      buy also writes to a log, which is harmless, and the more unsafe of the two is what counts.

      Given the Swift file:
        """swift
        /// @lint.effect non_idempotent
        func takePayment(_ price: Int) { stripe.charge(price) }

        func buy(_ item: Item) {
            logger.info("buying")
            takePayment(item.price)
        }
        """
      When the effect of every function is inferred from its body
      Then the bodies give:
        | function    | effect        | depth | rests on     |
        | takePayment | none          |       |              |
        | buy         | nonIdempotent | 1     | declarations |
